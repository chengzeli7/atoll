import Foundation

/// Aggregate CPU ticks from `HOST_CPU_LOAD_INFO`. The kernel counters are 32-bit and wrap around.
public struct CPUTicks: Equatable, Sendable {
    public var user: UInt32
    public var system: UInt32
    public var idle: UInt32
    public var nice: UInt32

    public init(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }

    /// Busy share of all cores between two samples, or nil when no tick elapsed.
    public static func usage(from old: CPUTicks, to new: CPUTicks) -> Double? {
        // Wrapping subtraction keeps a single counter overflow between samples correct.
        let busy = Double(new.user &- old.user) + Double(new.system &- old.system) + Double(new.nice &- old.nice)
        let total = busy + Double(new.idle &- old.idle)
        guard total > 0 else { return nil }
        return min(1, max(0, busy / total))
    }
}

/// Kernel memory pressure, as reported by `kern.memorystatus_vm_pressure_level` and dispatch sources.
public enum MemoryPressure: Int, Sendable, CaseIterable {
    case normal = 1, warning = 2, critical = 4

    public init?(kernelLevel: Int) {
        self.init(rawValue: kernelLevel)
    }

    /// Same wording as the Activity Monitor pressure graph.
    public var text: String {
        switch self {
        case .normal: "正常"
        case .warning: "警告"
        case .critical: "严重"
        }
    }
}

/// How much room is left for heavy work, using the `memory_pressure` free percentage.
public enum MemoryStrain: Sendable, Equatable {
    case calm, tight, critical

    /// Below this free percentage the machine is considered tight (16 GB rule of thumb).
    public static let tightBelow = 25
    public static let criticalBelow = 10

    public init(pressure: MemoryPressure, freePercent: Int?) {
        if pressure == .critical {
            self = .critical
        } else if let free = freePercent {
            self = free < Self.criticalBelow ? .critical : free < Self.tightBelow ? .tight : .calm
        } else {
            self = pressure == .warning ? .tight : .calm
        }
    }
}

public enum ThermalLevel: Int, Sendable, CaseIterable {
    case nominal, fair, serious, critical

    public init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .critical
        }
    }

    public var text: String {
        switch self {
        case .nominal: "正常"
        case .fair: "偏热"
        case .serious: "过热"
        case .critical: "严重过热"
        }
    }
}

public struct Battery: Equatable, Sendable {
    /// Charge in percent, 0...100.
    public var level: Int
    public var charging: Bool
    public var external: Bool
    public var charged: Bool

    public init(level: Int, charging: Bool, external: Bool, charged: Bool) {
        self.level = min(100, max(0, level))
        self.charging = charging
        self.external = external
        self.charged = charged
    }

    /// Parses one IOKit power source description. Only internal batteries count.
    public init?(description: [String: Any]) {
        guard description["Type"] as? String == "InternalBattery",
            description["Is Present"] as? Bool != false,
            let current = description["Current Capacity"] as? Int
        else { return nil }
        let maximum = description["Max Capacity"] as? Int ?? 100
        guard maximum > 0 else { return nil }
        self.init(
            level: Int((Double(current) * 100 / Double(maximum)).rounded()),
            charging: description["Is Charging"] as? Bool ?? false,
            external: description["Power Source State"] as? String == "AC Power",
            charged: description["Is Charged"] as? Bool ?? false)
    }

    public var text: String {
        let state =
            if charging { "充电中" } else if external && (charged || level >= 100) { "已充满" } else if external {
                "已接电源"
            } else { "电池供电" }
        return "\(level)% · \(state)"
    }
}

public struct ProcessUsage: Equatable, Sendable {
    public var name: String
    public var bytes: UInt64

    public init(name: String, bytes: UInt64) {
        self.name = name
        self.bytes = bytes
    }

    /// A bundled Java runtime can be used independently of the IDE that shipped it.
    public static func group(path: String, arguments: [String] = []) -> String? {
        let parts = path.split(separator: "/")
        if parts.last == "java" {
            let build = arguments.contains { argument in
                let name = argument.split(separator: ".").last
                return argument.hasPrefix("org.gradle.") || argument.hasPrefix("worker.org.gradle.")
                    || name == "GradleDaemon" || name == "GradleWorkerMain"
                    || name == "KotlinCompileDaemon" || name == "K2JVMCompiler"
            }
            return build ? "Gradle" : "java"
        }
        if let app = parts.first(where: { $0.hasSuffix(".app") && $0.count > 4 }) {
            return String(app.dropLast(4))
        }
        return parts.last.map(String.init)
    }

    /// RSS includes shared mappings. Footprint can include compressed or swapped pages.
    /// Bound each process by both readings before grouping, without scaling to the host total.
    static func residentEstimate(footprint: UInt64, resident: UInt64) -> UInt64 {
        min(footprint, resident)
    }

    /// Sums resident estimates per name and keeps the largest groups.
    public static func top(_ rows: [ProcessUsage], limit: Int) -> [ProcessUsage] {
        var sums: [String: UInt64] = [:]
        for row in rows where !row.name.isEmpty && row.bytes > 0 { sums[row.name, default: 0] += row.bytes }
        return sums.map { ProcessUsage(name: $0.key, bytes: $0.value) }
            .sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.name < $1.name }
            .prefix(max(0, limit)).map { $0 }
    }
}

public struct SystemSnapshot: Equatable, Sendable {
    /// Busy share of all cores, nil until two samples exist.
    public var cpu: Double?
    public var memoryUsed: UInt64
    public var memoryTotal: UInt64
    /// `kern.memorystatus_level`, the number `memory_pressure` prints as free percentage.
    public var freePercent: Int?
    public var pressure: MemoryPressure?
    public var swapUsed: UInt64?
    public var swapTotal: UInt64?
    public var diskFree: UInt64?
    public var diskTotal: UInt64?
    public var battery: Battery?
    public var thermal: ThermalLevel
    public var uptime: TimeInterval
    public var top: [ProcessUsage]

    public init(
        cpu: Double? = nil, memoryUsed: UInt64 = 0, memoryTotal: UInt64 = 0, freePercent: Int? = nil,
        pressure: MemoryPressure? = nil, swapUsed: UInt64? = nil, swapTotal: UInt64? = nil, diskFree: UInt64? = nil,
        diskTotal: UInt64? = nil, battery: Battery? = nil, thermal: ThermalLevel = .nominal,
        uptime: TimeInterval = 0, top: [ProcessUsage] = []
    ) {
        self.cpu = cpu
        self.memoryUsed = memoryUsed
        self.memoryTotal = memoryTotal
        self.freePercent = freePercent
        self.pressure = pressure
        self.swapUsed = swapUsed
        self.swapTotal = swapTotal
        self.diskFree = diskFree
        self.diskTotal = diskTotal
        self.battery = battery
        self.thermal = thermal
        self.uptime = uptime
        self.top = top
    }

    public var strain: MemoryStrain? {
        guard pressure != nil || freePercent != nil else { return nil }
        return MemoryStrain(pressure: pressure ?? .normal, freePercent: freePercent)
    }
    public var memoryFraction: Double? {
        memoryTotal > 0 ? min(1, Double(memoryUsed) / Double(memoryTotal)) : nil
    }
}

public enum SystemFormat {
    public static let placeholder = "—"

    /// Memory uses binary units like Activity Monitor; disks use decimal units like Finder.
    public static func bytes(_ value: UInt64, decimal: Bool = false) -> String {
        let base: Double = decimal ? 1000 : 1024
        let mb = Double(value) / (base * base)
        let gb = mb / base
        if gb >= base { return trimmed(gb / base, digits: 1) + " TB" }
        if gb >= 100 { return "\(Int(gb.rounded())) GB" }
        if gb >= 1 { return trimmed(gb, digits: 1) + " GB" }
        if mb >= 1 { return "\(Int(mb.rounded())) MB" }
        return value == 0 ? "0 MB" : "< 1 MB"
    }

    /// "11.2 / 16 GB" when both sides are gigabytes, otherwise both units are spelled out.
    public static func pair(_ used: UInt64, _ total: UInt64) -> String {
        let left = bytes(used)
        let right = bytes(total)
        if left.hasSuffix(" GB") && right.hasSuffix(" GB") { return left.dropLast(3) + " / " + right }
        return left + " / " + right
    }

    public static func percent(_ fraction: Double?) -> String {
        guard let fraction, fraction.isFinite else { return placeholder }
        return "\(Int((min(1, max(0, fraction)) * 100).rounded()))%"
    }

    public static func swap(used: UInt64?, total: UInt64?) -> String {
        guard let used, let total else { return placeholder }
        return total == 0 && used == 0 ? "未使用" : pair(used, total)
    }

    public static func uptime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return placeholder }
        let minutes = Int(seconds) / 60
        let hours = minutes / 60
        let days = hours / 24
        if days > 0 { return hours % 24 == 0 ? "\(days) 天" : "\(days) 天 \(hours % 24) 小时" }
        if hours > 0 { return minutes % 60 == 0 ? "\(hours) 小时" : "\(hours) 小时 \(minutes % 60) 分" }
        return minutes > 0 ? "\(minutes) 分钟" : "不到 1 分钟"
    }

    public static func top(_ rows: [ProcessUsage]) -> String {
        rows.isEmpty ? placeholder : rows.map { "\($0.name) ≈\(bytes($0.bytes))" }.joined(separator: "  ·  ")
    }

    private static func trimmed(_ value: Double, digits: Int) -> String {
        let text = String(format: "%.\(digits)f", value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }
}

/// Decides how a memory pressure event reaches the user. Events arrive from a dispatch source, never a poll.
public struct MemoryAlertPolicy: Sendable {
    public enum Decision: Equatable, Sendable { case none, quiet, interrupt, retract }
    public static let cooldown: TimeInterval = 15 * 60
    private var lastQuiet: Date?
    private var lastInterrupt: Date?

    public init() {}

    public mutating func decide(_ pressure: MemoryPressure, freePercent: Int?, now: Date = .now) -> Decision {
        if pressure == .normal { return .retract }
        func cooled(_ date: Date?) -> Bool { date.map { now.timeIntervalSince($0) >= Self.cooldown } ?? true }
        switch MemoryStrain(pressure: pressure, freePercent: freePercent) {
        case .critical where cooled(lastInterrupt):
            lastInterrupt = now
            lastQuiet = now
            return .interrupt
        case .tight where cooled(lastQuiet), .critical where cooled(lastQuiet):
            lastQuiet = now
            return .quiet
        default: return .none
        }
    }
}

public enum MemoryAlert {
    /// Producer name for alerts Atoll raises itself. They live only in memory, never in `alerts.json`.
    public static let source = "atoll"

    public static func make(
        _ decision: MemoryAlertPolicy.Decision, freePercent: Int?, top: ProcessUsage?, now: Date = .now
    ) -> Alert? {
        let priority: Alert.Priority
        switch decision {
        case .quiet: priority = .quiet
        case .interrupt: priority = .interrupt
        case .none, .retract: return nil
        }
        var parts: [String] = []
        if let freePercent { parts.append("空闲 \(freePercent)%") }
        if let top { parts.append("最占内存 \(top.name) ≈\(SystemFormat.bytes(top.bytes))") }
        return Alert(
            id: "atoll-memory-\(Int(now.timeIntervalSince1970 * 1000))", source: source, priority: priority,
            title: priority == .interrupt ? "内存告急" : "内存吃紧", summary: parts.joined(separator: " · "),
            createdAt: now)
    }
}
