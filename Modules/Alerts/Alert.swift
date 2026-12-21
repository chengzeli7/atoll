import Darwin
import Foundation

/// A short-lived notice dropped into `~/.atoll/alerts.json` by Z3 Code, Feishu bridges or scripts.
public struct Alert: Hashable, Sendable, Identifiable {
    public enum Priority: String, Sendable {
        case interrupt, quiet
    }
    public let id: String
    /// Producer name, e.g. "z3" or "feishu". Unknown names are kept and get a neutral icon.
    public let source: String
    public let priority: Priority
    public let title: String
    public let summary: String
    public let url: URL?
    public let createdAt: Date?

    public init(
        id: String, source: String, priority: Priority, title: String, summary: String = "",
        url: URL? = nil, createdAt: Date? = nil
    ) {
        self.id = id
        self.source = source
        self.priority = priority
        self.title = title
        self.summary = summary
        self.url = url
        self.createdAt = createdAt
    }

    /// Accepts web links with a host and app deep links. Local files and script schemes are refused.
    public static func destination(_ text: String?) -> URL? {
        guard let text, let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
            let scheme = url.scheme?.lowercased()
        else { return nil }
        if ["http", "https"].contains(scheme) { return url.host?.isEmpty == false ? url : nil }
        return ["file", "data", "javascript", "x-apple.systempreferences"].contains(scheme) ? nil : url
    }
}

public enum AlertFile {
    public static let name = "alerts.json"

    /// Decodes an array, a single alert object, or `{"alerts": [...]}`. Returns nil for unreadable JSON.
    public static func decode(_ bytes: Data) -> [Alert]? {
        guard let object = try? JSONSerialization.jsonObject(with: bytes) else { return nil }
        return uniqueAlerts(in: object)
    }

    private static func uniqueAlerts(in object: Any) -> [Alert] {
        var seen = Set<String>()
        return rows(object).compactMap(alert).filter { seen.insert($0.id).inserted }
    }

    /// Removes consumed alerts from the file the producers write. Other entries and unknown keys stay untouched.
    @discardableResult
    public static func purge(
        _ ids: Set<String>, at file: URL, priority: Alert.Priority? = nil, lockTimeout: Duration = .seconds(2)
    ) throws -> Bool {
        var ids = ids
        return try purge(&ids, at: file, priority: priority, lockTimeout: lockTimeout, matching: nil)
    }

    fileprivate static func purge(
        _ ids: inout Set<String>, at file: URL, priority: Alert.Priority?, lockTimeout: Duration,
        matching snapshots: Set<Alert>?
    ) throws -> Bool {
        guard !ids.isEmpty else { return false }
        // Coordinate the entire read-modify-write with the Z3 producer. Bound contention
        // so a stalled producer cannot block the user-initiated clear indefinitely.
        let lock = file.deletingLastPathComponent().appendingPathComponent(".alerts.lock")
        let fd = open(lock.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else {
            if errno == ENOENT { return false }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { close(fd) }
        let deadline = ContinuousClock.now.advanced(by: lockTimeout)
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            let code = errno
            guard (code == EWOULDBLOCK || code == EINTR), ContinuousClock.now < deadline else {
                throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
            }
            if code == EWOULDBLOCK { usleep(2_000) }
        }
        let data: Data
        do { data = try Data(contentsOf: file) } catch CocoaError.fileReadNoSuchFile { return false }
        let object = try JSONSerialization.jsonObject(with: data)
        // A producer may have replaced a row before the directory watcher caught up.
        // Keep replacements unread while committing the rest of the batch.
        if let snapshots {
            for item in uniqueAlerts(in: object)
            where item.priority == .quiet && ids.contains(item.id) && !snapshots.contains(item) {
                ids.remove(item.id)
            }
        }
        func keep(_ row: Any) -> Bool {
            guard let row = row as? [String: Any], let id = row["id"] as? String else { return true }
            if let priority, decodedPriority(row) != priority { return true }
            return !ids.contains(id.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let result: Any
        switch object {
        case let list as [Any]:
            let kept = list.filter { keep($0) }
            guard kept.count != list.count else { return false }
            result = kept
        case var document as [String: Any]:
            if let list = document["alerts"] as? [Any] {
                let kept = list.filter { keep($0) }
                guard kept.count != list.count else { return false }
                document["alerts"] = kept
                result = document
            } else if !keep(document) {
                result = [Any]()
            } else {
                return false
            }
        default: return false
        }
        let output = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        try output.write(to: file, options: .atomic)
        return true
    }

    private static func rows(_ object: Any) -> [Any] {
        switch object {
        case let list as [Any]: list
        case let document as [String: Any]:
            (document["alerts"] as? [Any]) ?? (document["id"] != nil ? [document] : [])
        default: []
        }
    }

    private static func decodedPriority(_ row: [String: Any]) -> Alert.Priority {
        (row["priority"] as? String).flatMap { Alert.Priority(rawValue: $0.lowercased()) } ?? .quiet
    }

    private static func alert(_ row: Any) -> Alert? {
        guard let row = row as? [String: Any],
            let id = (row["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty,
            let title = (row["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty
        else { return nil }
        let source = (row["source"] as? String)?.lowercased() ?? ""
        // Anything not explicitly interrupting stays quiet.
        let priority = decodedPriority(row)
        let summary = (row["summary"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Alert(
            id: id, source: source, priority: priority, title: title, summary: summary,
            url: Alert.destination(row["url"] as? String), createdAt: date(row["createdAt"]))
    }

    static func date(_ value: Any?) -> Date? {
        switch value {
        case let text as String:
            if let date = try? Date(text, strategy: .iso8601) { return date }
            if let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) {
                return date
            }
            return Double(text).flatMap { date(NSNumber(value: $0)) }
        case let number as NSNumber:
            let seconds = number.doubleValue
            // Millisecond timestamps are common in JavaScript producers.
            return Date(timeIntervalSince1970: seconds > 1e11 ? seconds / 1000 : seconds)
        default: return nil
        }
    }
}

/// In-memory alert state. Nothing is kept after an alert has been shown or opened.
public struct AlertInbox: Sendable {
    /// Interrupts older than this are retired silently, e.g. after Atoll was not running.
    public static let staleAfter: TimeInterval = 600
    public private(set) var unread: [Alert] = []
    public private(set) var pending: [Alert] = []
    // A producer can promote an already read quiet alert to an interrupt with the same ID.
    private var consumed: [String: Alert.Priority] = [:]
    /// Quiet alerts read from the file, newest first.
    private var filed: [Alert] = []
    /// Alerts Atoll raises itself. They never touch the file, so a reload must not drop them.
    private var local: [Alert] = []

    public init() {}

    /// Reconciles with the latest file contents and returns ids to purge from the file.
    @discardableResult
    public mutating func sync(_ incoming: [Alert], now: Date = .now) -> Set<String> {
        var stale = Set<String>()
        var quiet: [Alert] = []
        var loud: [Alert] = []
        for alert in incoming where consumed[alert.id] != .interrupt {
            if alert.priority == .quiet {
                if consumed[alert.id] == nil { quiet.append(alert) }
            } else if let created = alert.createdAt, now.timeIntervalSince(created) > Self.staleAfter {
                consumed[alert.id] = .interrupt
                stale.insert(alert.id)
            } else {
                loud.append(alert)
            }
        }
        let order = Dictionary(quiet.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        filed = quiet.sorted {
            let a = $0.createdAt ?? .distantPast
            let b = $1.createdAt ?? .distantPast
            return a != b ? a > b : order[$0.id, default: 0] > order[$1.id, default: 0]
        }
        let queued = Set(pending.map(\.id))
        let ownIDs = Set(local.map(\.id))
        pending = pending.filter { item in ownIDs.contains(item.id) || loud.contains { $0.id == item.id } }
            + loud.filter { !queued.contains($0.id) }
        merge()
        return stale
    }

    /// Adds an alert raised inside Atoll. A newer alert from the same source replaces the older one.
    public mutating func post(_ alert: Alert) {
        retract(source: alert.source)
        local.append(alert)
        if alert.priority == .interrupt {
            pending.append(alert)
        } else {
            merge()
        }
    }

    /// Withdraws in-app alerts of one source that have not been shown or opened yet.
    @discardableResult
    public mutating func retract(source: String) -> Bool {
        let ids = Set(local.filter { $0.source == source }.map(\.id))
        guard !ids.isEmpty else { return false }
        local.removeAll { ids.contains($0.id) }
        let before = unread.count + pending.count
        pending.removeAll { ids.contains($0.id) }
        merge()
        return unread.count + pending.count != before
    }

    private mutating func merge() {
        let own = local.filter { $0.priority == .quiet && consumed[$0.id] == nil }
        guard !own.isEmpty else {
            unread = filed
            return
        }
        // Stable merge by date; in-app alerts win ties because they were just raised.
        unread = (own + filed).enumerated().sorted {
            let a = $0.element.createdAt ?? .distantPast
            let b = $1.element.createdAt ?? .distantPast
            return a != b ? a > b : $0.offset < $1.offset
        }.map(\.element)
    }

    /// Takes the next interrupt. It is consumed at once so a file reload cannot show it again.
    public mutating func takeInterrupt() -> Alert? {
        guard !pending.isEmpty else { return nil }
        let alert = pending.removeFirst()
        consumed[alert.id] = .interrupt
        local.removeAll { $0.id == alert.id }
        return alert
    }

    /// Commit the file change first so a failed write leaves the list available for retry.
    public mutating func clearUnread(at file: URL) throws {
        try clearUnread(Set(unread), at: file)
    }

    public mutating func clearUnread(_ seen: Set<Alert>, at file: URL) throws {
        let current = seen.intersection(unread)
        guard !current.isEmpty else { return }
        var ids = Set(filed.filter(current.contains).map(\.id))
        _ = try AlertFile.purge(&ids, at: file, priority: .quiet, lockTimeout: .milliseconds(150),
                                matching: current)
        ids.formUnion(local.filter(current.contains).map(\.id))
        for id in ids { consumed[id] = .quiet }
        filed.removeAll { ids.contains($0.id) }
        local.removeAll(where: current.contains)
        merge()
    }

    /// Removes an unread alert for good.
    @discardableResult
    public mutating func read(_ id: String) -> Alert? {
        guard let index = unread.firstIndex(where: { $0.id == id }) else { return nil }
        consumed[id] = .quiet
        filed.removeAll { $0.id == id }
        local.removeAll { $0.id == id }
        return unread.remove(at: index)
    }
}
