import AppKit
import AtollCore

struct WheelGesture {
    enum Result { case pass, consume, switchPage }
    private var distance = 0.0
    private var last = -Double.infinity
    private var locked = false

    mutating func route(
        dx: Double, dy: Double, precise: Bool, atTop: Bool, momentum: Bool,
        began: Bool, time: Double, music: Bool
    ) -> Result {
        let horizontal = abs(dx) > abs(dy)
        if momentum { return horizontal || (locked && time - last < 0.32) ? .consume : .pass }
        if began || time - last > 0.32 {
            locked = false
            distance = 0
        }
        if !horizontal && (precise || (music ? dy >= 0 : dy <= 0 || !atTop)) {
            distance = 0
            return .pass
        }
        last = time
        guard !locked else { return .consume }
        let delta = abs(dx) > abs(dy) ? dx : dy
        if distance * delta < 0 { distance = 0 }
        distance += delta
        guard abs(distance) >= (precise ? 14 : 0.01) else { return .consume }
        locked = true
        return .switchPage
    }
}

@MainActor final class ExitGrace {
    private var pending: Task<Void, Never>?

    func cancel() {
        pending?.cancel()
        pending = nil
    }

    func leave(
        inside: @escaping @MainActor () -> Bool, held: @escaping @MainActor () -> Bool,
        collapse: @escaping @MainActor () -> Void
    ) {
        guard pending == nil else { return }
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(320)) } catch { return }
            self?.pending = nil
            if !inside() && !held() { collapse() }
        }
    }
}
