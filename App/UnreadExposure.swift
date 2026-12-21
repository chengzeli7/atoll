import AtollCore
import Foundation

/// Settle elapsed intervals at viewport changes and on exit. No polling or delayed callbacks.
struct UnreadExposure {
    typealias Instant = SuspendingClock.Instant
    private var starts: [Alert: Instant] = [:]
    private var seen: Set<Alert> = []

    mutating func update(visible: Set<Alert>, at now: Instant) {
        for (item, start) in starts where now - start >= .milliseconds(800) {
            seen.insert(item)
        }
        starts = starts.filter { visible.contains($0.key) && !seen.contains($0.key) }
        for item in visible where !seen.contains(item) && starts[item] == nil {
            starts[item] = now
        }
    }

    mutating func retain(_ unread: Set<Alert>) {
        seen.formIntersection(unread)
        starts = starts.filter { unread.contains($0.key) }
    }

    mutating func finish(at now: Instant) -> Set<Alert> {
        update(visible: [], at: now)
        defer { self = Self() }
        return seen
    }
}
