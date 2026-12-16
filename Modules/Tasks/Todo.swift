import Foundation

public struct Todo: Decodable, Equatable, Sendable {
    public enum Bucket: String, Decodable, Sendable {
        case needsYou = "needs_you"
        case working, waiting, done
    }
    public struct Action: Decodable, Equatable, Sendable {
        public let type: String
        public let target: String?
        public var destination: URL? {
            guard let target, let url = URL(string: target), let scheme = url.scheme?.lowercased() else {
                return nil
            }
            switch type {
            case "url" where ["http", "https"].contains(scheme) && url.host != nil: return url
            case "deeplink" where !["file", "data", "javascript", "x-apple.systempreferences"].contains(scheme):
                return url
            default: return nil
            }
        }
    }
    public let id, title: String
    public let bucket: Bucket
    public let source, status: String?
    public let priority: Int?
    public let progress: Double?
    public let dueAt, updatedAt: Date?
    public let action: Action?

    public func imminent(_ now: Date) -> Bool {
        guard let dueAt else { return false }
        return dueAt.timeIntervalSince(now) <= 3600
    }
    private func rank(_ now: Date) -> Int {
        if bucket == .needsYou || imminent(now) { return 0 }
        return bucket == .working ? 1 : 2
    }
    public static func ordered(_ items: [Todo], now: Date = .now) -> [Todo] {
        items.filter { $0.bucket != .done }.sorted {
            ($0.rank(now), $0.priority ?? 4, -($0.updatedAt ?? .distantPast).timeIntervalSince1970, $0.id) < (
                $1.rank(now), $1.priority ?? 4, -($1.updatedAt ?? .distantPast).timeIntervalSince1970, $1.id
            )
        }
    }
}

public struct TodoList {
    private var latest: [Todo] = []
    public private(set) var visible: [Todo] = []
    public var frozen = false {
        didSet { if !frozen { visible = Todo.ordered(latest) } }
    }
    public init() {}
    public mutating func replace(_ tasks: [Todo]) {
        latest = tasks
        if !frozen { visible = Todo.ordered(tasks) }
    }
    public func current(_ item: Todo) -> Bool { latest.contains(item) }
}

public enum TodoFile {
    private struct Row: Decodable {
        let item: Todo?
        init(from decoder: Decoder) { item = try? Todo(from: decoder) }
    }
    private struct Document: Decodable {
        let schemaVersion: Int
        let items: [Row]
    }

    public static func decode(_ bytes: Data) -> [Todo]? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom {
            let value = try $0.singleValueContainer().decode(String.self)
            if let date = try? Date(value, strategy: .iso8601) { return date }
            return try Date(value, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        }
        guard let doc = try? decoder.decode(Document.self, from: bytes), doc.schemaVersion == 1 else { return nil }
        var seen = Set<String>()
        let valid = doc.items.compactMap(\.item).filter {
            !$0.id.isEmpty && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && (1...4).contains($0.priority ?? 4) && (0...1).contains($0.progress ?? 0)
                && seen.insert($0.id).inserted
        }
        return valid.isEmpty && !doc.items.isEmpty ? nil : valid
    }
}
