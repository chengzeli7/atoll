import Darwin
import Foundation
import IOKit.ps

/// Direct kernel reads. Each call is a handful of syscalls; nothing here schedules work on its own.
public enum SystemProbe {
    private static let host = mach_host_self()

    public static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = info.cpu_ticks
        return CPUTicks(user: ticks.0, system: ticks.1, idle: ticks.2, nice: ticks.3)
    }

    /// Used memory in the Activity Monitor sense: app memory, wired and compressed pages.
    public static func memory() -> (used: UInt64, total: UInt64)? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        var page: vm_size_t = 0
        guard result == KERN_SUCCESS, host_page_size(host, &page) == KERN_SUCCESS,
            let total: UInt64 = sysctl("hw.memsize", UInt64(0))
        else { return nil }
        let anonymous = UInt64(stats.internal_page_count)
        let app = anonymous - min(anonymous, UInt64(stats.purgeable_count))
        let pages = app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        return (min(total, pages * UInt64(page)), total)
    }

    /// The figure `memory_pressure` prints as "System-wide memory free percentage".
    public static func freePercent() -> Int? {
        sysctl("kern.memorystatus_level", Int32(0)).map(Int.init)
    }

    public static func pressure() -> MemoryPressure? {
        sysctl("kern.memorystatus_vm_pressure_level", Int32(0)).flatMap { MemoryPressure(kernelLevel: Int($0)) }
    }

    public static func swap() -> (used: UInt64, total: UInt64)? {
        guard let usage = sysctl("vm.swapusage", xsw_usage()) else { return nil }
        return (usage.xsu_used, usage.xsu_total)
    }

    /// Space on the boot volume as Finder reports it, including purgeable space.
    public static func disk() -> (free: UInt64, total: UInt64)? {
        // A fresh URL avoids Foundation's per-instance resource value cache.
        let url = URL(fileURLWithPath: "/", isDirectory: true)
        if let values = try? url.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey,
        ]),
            let free = values.volumeAvailableCapacityForImportantUsage, free > 0,
            let total = values.volumeTotalCapacity, total > 0
        {
            return (UInt64(free), UInt64(total))
        }
        var info = statfs()
        guard statfs("/", &info) == 0 else { return nil }
        return (UInt64(info.f_bavail) * UInt64(info.f_bsize), UInt64(info.f_blocks) * UInt64(info.f_bsize))
    }

    public static func battery() -> Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in list {
            if let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue()
                as? [String: Any], let battery = Battery(description: description)
            {
                return battery
            }
        }
        return nil
    }

    /// Wall-clock time since boot, sleep included, like `uptime`.
    public static func uptime(now: Date = .now) -> TimeInterval {
        guard let boot = sysctl("kern.boottime", timeval()), boot.tv_sec > 0 else {
            return ProcessInfo.processInfo.systemUptime
        }
        return max(0, now.timeIntervalSince1970 - (Double(boot.tv_sec) + Double(boot.tv_usec) / 1e6))
    }

    /// KERN_PROCARGS2 returns argc, the executable path, padding, argv and the environment.
    /// Only inspect argv, and only for Java launchers.
    static func arguments(_ bytes: ArraySlice<UInt8>) -> [String] {
        let header = MemoryLayout<Int32>.size
        guard bytes.count > header else { return [] }
        let argc = bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        guard argc > 0, let end = bytes.dropFirst(header).firstIndex(of: 0) else { return [] }
        var rest = bytes[end...].drop(while: { $0 == 0 })
        var result: [String] = []
        for _ in 0..<argc {
            guard let next = rest.firstIndex(of: 0) else { break }
            result.append(String(decoding: rest[..<next], as: UTF8.self))
            rest = rest[(next + 1)...]
        }
        return result
    }

    private static func javaArguments(pid: pid_t, buffer: inout [UInt8]) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        if buffer.isEmpty {
            buffer = [UInt8](repeating: 0, count: Int(sysctl("kern.argmax", Int32(0)) ?? 0))
        }
        var size = buffer.count
        guard size > 0 else { return [] }
        let status = buffer.withUnsafeMutableBytes {
            Darwin.sysctl(&mib, 3, $0.baseAddress, &size, nil, 0)
        }
        return status == 0 ? arguments(buffer.prefix(size)) : []
    }

    /// Largest estimated resident groups. Processes of other users are skipped silently.
    public static func topProcesses(limit: Int) -> [ProcessUsage] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard count > 0 else { return [] }
        var path = [CChar](repeating: 0, count: 4096)
        var rows: [ProcessUsage] = []
        rows.reserveCapacity(Int(count))
        var seen = Set<pid_t>()
        var argumentBuffer: [UInt8] = []
        for pid in pids.prefix(Int(count)) where pid > 0 && seen.insert(pid).inserted {
            var usage = rusage_info_v0()
            let status = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V0, $0)
                }
            }
            guard status == 0 else { continue }
            let estimate = ProcessUsage.residentEstimate(
                footprint: usage.ri_phys_footprint, resident: usage.ri_resident_size)
            guard estimate > 0 else { continue }
            let length = proc_pidpath(pid, &path, UInt32(path.count))
            guard length > 0 else { continue }
            let bytes = path.prefix(Int(length)).map { UInt8(bitPattern: $0) }
            let executable = String(decoding: bytes, as: UTF8.self)
            let args = executable.hasSuffix("/java") ? javaArguments(pid: pid, buffer: &argumentBuffer) : []
            guard let name = ProcessUsage.group(path: executable, arguments: args) else { continue }
            rows.append(ProcessUsage(name: name, bytes: estimate))
        }
        return ProcessUsage.top(rows, limit: limit)
    }

    static func sysctl<T>(_ name: String, _ initial: T) -> T? {
        var value = initial
        var size = MemoryLayout<T>.size
        let status = withUnsafeMutableBytes(of: &value) { sysctlbyname(name, $0.baseAddress, &size, nil, 0) }
        return status == 0 && size == MemoryLayout<T>.size ? value : nil
    }
}

/// Serializes expensive process scans outside the main actor.
public actor SystemSampler {
    private var previous: CPUTicks?
    private var disk: (free: UInt64, total: UInt64)?
    private var samples = 0
    /// Disk space changes slowly; refresh it every few samples.
    public static let diskEvery = 5

    private let scan: @Sendable (Int) -> [ProcessUsage]
    private let ticks: @Sendable () -> CPUTicks?

    public init(
        scan: @escaping @Sendable (Int) -> [ProcessUsage] = SystemProbe.topProcesses,
        ticks: @escaping @Sendable () -> CPUTicks? = SystemProbe.cpuTicks
    ) {
        self.scan = scan
        self.ticks = ticks
    }

    public func largestProcess() -> ProcessUsage? {
        guard !Task.isCancelled else { return nil }
        return scan(1).first
    }

    /// Forgets the CPU baseline so the next visit never averages over the hidden period.
    public func reset() {
        previous = nil
        samples = 0
    }

    public func sample(processes: Int = 3) -> SystemSnapshot {
        let ticks = self.ticks()
        let cpu = both(previous, ticks).flatMap { CPUTicks.usage(from: $0, to: $1) }
        // Idle cores may not tick between close samples; keep the baseline until a delta exists.
        if cpu != nil || previous == nil { previous = ticks }
        if samples % Self.diskEvery == 0 || disk == nil { disk = SystemProbe.disk() }
        samples += 1
        let memory = SystemProbe.memory()
        let swap = SystemProbe.swap()
        return SystemSnapshot(
            cpu: cpu, memoryUsed: memory?.used ?? 0, memoryTotal: memory?.total ?? 0,
            freePercent: SystemProbe.freePercent(), pressure: SystemProbe.pressure(), swapUsed: swap?.used,
            swapTotal: swap?.total, diskFree: disk?.free, diskTotal: disk?.total, battery: SystemProbe.battery(),
            thermal: ThermalLevel(ProcessInfo.processInfo.thermalState), uptime: SystemProbe.uptime(),
            top: processes > 0 ? scan(processes) : [])
    }
}

private func both<A, B>(_ a: A?, _ b: B?) -> (A, B)? {
    guard let a, let b else { return nil }
    return (a, b)
}
