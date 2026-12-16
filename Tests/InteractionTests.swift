import AppKit
import Testing

@testable import Atoll
@testable import AtollCore

@Test func wheelDirectionsAndMomentum() {
    var wheel = WheelGesture()
    func roll(
        _ x: Double, _ y: Double, _ time: Double, music: Bool = true, shift: Bool = false,
        precise: Bool = false, began: Bool = false, momentum: Bool = false
    ) -> WheelGesture.Result {
        wheel.route(
            dx: x, dy: y, precise: precise, shift: shift, momentum: momentum,
            began: began, time: time, music: music)
    }
    #expect(roll(0, 1, 0) == .switchPage)
    #expect(roll(0, 1, 0.01, music: false) == .pass)
    #expect(roll(1, 0, 0.05, music: false) == .consume)
    #expect(roll(0, -1, 0.4, music: false, shift: true) == .switchPage)
    #expect(roll(0, -1, 0.8) == .switchPage)
    #expect(roll(-1, 0, 1.2, music: false) == .switchPage)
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
    func tap(_ title: String) throws {
        let button = try #require(
            panel.island.subviews.compactMap { $0 as? Control }.first { $0.toolTip == title })
        #expect(!button.isHidden && button.isEnabled)
        if title == "切换页面" { #expect(button.frame.width >= 72 && button.frame.height >= 22) }
        button.performClick(nil)
    }
    try tap("查看任务")
    #expect(panel.island.surface == .tasks(0))
    try tap("返回音乐")
    #expect(panel.island.surface == .music)
    try tap("切换页面")
    #expect(panel.island.surface == .tasks(0))
}
