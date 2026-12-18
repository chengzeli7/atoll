import AppKit
import AtollCore

struct WheelGesture {
    enum Result: Equatable { case pass, consume, switchPage(PageSwitch.Tab) }
    private var distance = 0.0
    private var horizontalDistance = false
    private var last = -Double.infinity
    private var lockedUntil = -Double.infinity
    private var scrollingList = false
    private var switched = false

    mutating func route(
        dx: Double, dy: Double, precise: Bool, atTop: Bool, atBottom: Bool, momentum: Bool,
        began: Bool, time: Double, page: PageSwitch.Tab, phased: Bool = false
    ) -> Result {
        let horizontal = abs(dx) > abs(dy)
        // Trackpads supply a gesture boundary. Group unphased wheel ticks by their gap.
        if began || (!phased && time - last > 0.2 && !momentum) {
            distance = 0
            scrollingList = false
            switched = false
        }
        last = time
        if switched || time < lockedUntil { return .consume }
        if momentum { return !horizontal && page == .tasks ? .pass : .consume }

        // Once the list moves, it owns the rest of this gesture, including its end event.
        if page == .tasks && scrollingList { return .pass }
        let delta = horizontal ? dx : dy
        guard delta != 0 else { return page == .tasks ? .pass : .consume }
        if horizontal {
            // Horizontal swipes remain a shortcut between music and tasks.
            guard (page == .music && dx < 0) || (page == .tasks && dx > 0) else { return .consume }
        } else if dy < 0 ? !atBottom : !atTop {
            scrollingList = true
            return .pass
        }

        // AppKit already applies the user's natural scrolling preference.
        if horizontalDistance != horizontal || distance.sign != delta.sign { distance = 0 }
        horizontalDistance = horizontal
        distance += delta
        guard abs(distance) >= (precise ? 24 : 0.01) else { return .consume }
        switched = true
        lockedUntil = time + 0.24
        return .switchPage(delta < 0 ? page.next : page.previous)
    }
}

@MainActor final class ExitGrace {
    private(set) var pending: Task<Void, Never>?

    func cancel() {
        pending?.cancel()
        pending = nil
    }

    func leave(
        inside: @escaping @MainActor () -> Bool, held: @escaping @MainActor () -> Bool,
        collapse: @escaping @MainActor () -> Void
    ) {
        guard pending == nil else { return }
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(180))
        pending = Task { [weak self] in
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            guard !Task.isCancelled else { return }
            self?.pending = nil
            if !inside() && !held() { collapse() }
        }
    }
}

/// One-shot timer for the interrupt capsule. Restarting replaces the previous deadline.
@MainActor final class Countdown {
    private(set) var pending: Task<Void, Never>?
    var fire: () -> Void = {}

    func start(_ delay: Duration) {
        cancel()
        let deadline = ContinuousClock.now.advanced(by: delay)
        pending = Task { [weak self] in
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.pending = nil
            self.fire()
        }
    }

    func cancel() {
        pending?.cancel()
        pending = nil
    }
}
