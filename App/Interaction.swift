import AppKit
import AtollCore

struct WheelGesture {
    enum Result { case pass, consume, switchPage }
    private var distance = 0.0
    private var last = -Double.infinity
    private var lockedUntil = -Double.infinity
    private var startedAtTop = false

    mutating func lock(after time: Double) {
        lockedUntil = time + 0.24
        distance = 0
    }

    mutating func route(
        dx: Double, dy: Double, precise: Bool, atTop: Bool, momentum: Bool,
        began: Bool, time: Double, music: Bool
    ) -> Result {
        let horizontal = abs(dx) > abs(dy)
        let fresh = began || time - last > 0.2
        last = time
        if fresh {
            distance = 0
            startedAtTop = atTop
        }
        if !atTop { startedAtTop = false }
        if time < lockedUntil { return .consume }
        if momentum { return horizontal || music ? .consume : .pass }
        if !music && !horizontal {
            if !atTop || dy <= 0 { return .pass }
            // Never promote the gesture that brought the list to its top.
            guard startedAtTop else { return .consume }
        }
        let delta = horizontal ? dx : dy
        guard music ? delta < 0 : delta > 0 else { return .consume }
        distance += abs(delta)
        guard distance >= (precise ? 24 : 0.01) else { return .consume }
        lock(after: time)
        return .switchPage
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
