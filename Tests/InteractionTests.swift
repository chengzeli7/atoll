import AppKit
import Testing

@testable import Atoll
@testable import AtollCore

@Test func wheelDirectionsAndMomentum() {
    var wheel = WheelGesture()
    func roll(
        _ x: Double, _ y: Double, _ time: Double, music: Bool = true, atTop: Bool = true,
        precise: Bool = false, began: Bool = false, momentum: Bool = false
    ) -> WheelGesture.Result {
        wheel.route(
            dx: x, dy: y, precise: precise, atTop: atTop, momentum: momentum,
            began: began, time: time, music: music)
    }
    #expect(roll(0, 1, 0) == .pass)
    #expect(roll(0, -1, 0.01) == .switchPage)
    #expect(roll(0, 1, 0.05, music: false) == .consume)
    #expect(roll(0, -1, 0.4, music: false) == .pass)
    #expect(roll(0, 1, 0.5, music: false, atTop: false) == .pass)
    #expect(roll(0, 1, 0.6, music: false) == .switchPage)
    #expect(roll(-1, 0, 1.2) == .switchPage)
    #expect(roll(0, 40, 2, precise: true, began: true) == .pass)
    #expect(roll(-7, 2, 2.1, precise: true) == .consume)
    #expect(roll(-8, 1, 2.2, precise: true) == .switchPage)
    #expect(roll(-35, 1, 2.3, music: false, precise: true) == .consume)
    #expect(roll(-28, 1, 3, music: false, precise: true, momentum: true) == .consume)
    #expect(roll(1, 24, 3.4, music: false, precise: true, began: true) == .pass)
    #expect(roll(0, 19, 3.5, music: false, precise: true, momentum: true) == .pass)
    #expect(roll(18, -1, 4, music: false, precise: true, began: true) == .switchPage)
}

@MainActor @Test func exitDelayAndGuards() async throws {
    let grace = ExitGrace()
    var inside = false
    var pressed = false
    var count = 0
    func leave() {
        grace.leave(inside: { inside }, held: { pressed }, collapse: { count += 1 })
    }
    leave()
    try await Task.sleep(for: .milliseconds(100))
    #expect(count == 0)
    grace.cancel()
    try await Task.sleep(for: .milliseconds(280))
    #expect(count == 0)
    pressed = true
    leave()
    try await Task.sleep(for: .milliseconds(390))
    #expect(count == 0)
    pressed = false
    inside = true
    leave()
    try await Task.sleep(for: .milliseconds(390))
    #expect(count == 0)
    inside = false
    leave()
    try await Task.sleep(for: .milliseconds(390))
    #expect(count == 1)
}

@MainActor @Test func contextControls() throws {
    _ = NSApplication.shared
    let media = Media()
    let panel = Panel(screen: try #require(NSScreen.screens.first), media: media)
    defer {
        panel.collapse()
        panel.close()
    }
    media.accept(try JSONDecoder().decode(Track.self, from: Data(#"{"title":"Track","playing":true}"#.utf8)))
    panel.expand()
    let tabs = panel.island.pages
    let position = CGRect(x: 20, y: 10, width: 72, height: 26)
    #expect(tabs.frame == position)
    #expect(panel.island.cover.frame == CGRect(x: 20, y: 53, width: 88, height: 88))
    tabs.tasksButton.performClick(nil)
    #expect(panel.island.surface == .tasks(0))
    #expect(tabs.frame == position)
    #expect(panel.island.cover.isHidden)
    tabs.musicButton.performClick(nil)
    #expect(panel.island.surface == .music)
    #expect(tabs.frame == position)
}
