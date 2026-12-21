import AppKit
import Testing

@testable import Atoll
@testable import AtollCore

@Test func wheelDirectionsAndMomentum() {
    var wheel = WheelGesture()
    func roll(
        _ x: Double, _ y: Double, _ time: Double, page: PageSwitch.Tab = .music,
        atTop: Bool = true, atBottom: Bool = true, precise: Bool = false,
        began: Bool = false, momentum: Bool = false
    ) -> WheelGesture.Result {
        wheel.route(
            dx: x, dy: y, precise: precise, atTop: atTop, atBottom: atBottom, momentum: momentum,
            began: began, time: time, page: page, phased: precise)
    }
    #expect(roll(0, -1, 0) == .switchPage(.tasks))
    #expect(roll(0, 1, 0.05, page: .tasks) == .consume)
    #expect(roll(0, -1, 0.6, page: .tasks, atBottom: false) == .pass)
    #expect(roll(0, -1, 0.7, page: .tasks, atTop: false) == .pass)
    #expect(roll(0, -1, 1, page: .tasks, atTop: false) == .switchPage(.inbox))
    #expect(roll(0, 1, 1.4, page: .tasks, atTop: false) == .pass)
    #expect(roll(0, 1, 1.5, page: .tasks) == .pass)
    #expect(roll(0, 1, 1.8, page: .tasks) == .switchPage(.music))
    #expect(roll(-10, 2, 2.1, precise: true, began: true) == .consume)
    #expect(roll(-14, 1, 2.2, precise: true) == .switchPage(.tasks))
    #expect(roll(-35, 1, 2.3, page: .tasks, precise: true) == .consume)
    #expect(roll(-28, 1, 3, page: .tasks, precise: true, momentum: true) == .consume)
    #expect(roll(24, -1, 4, page: .tasks, precise: true, began: true) == .switchPage(.music))
    #expect(roll(-30, 0, 5, page: .settings) == .consume)
    #expect(roll(30, 0, 6, page: .settings) == .consume)
}

@Test func trackpadNeedsANewGestureAtTheListEdge() {
    var wheel = WheelGesture()
    func roll(
        _ dy: Double, _ time: Double, bottom: Bool = true, began: Bool = false,
        momentum: Bool = false, page: PageSwitch.Tab = .tasks
    ) -> WheelGesture.Result {
        wheel.route(
            dx: 0, dy: dy, precise: true, atTop: false, atBottom: bottom, momentum: momentum,
            began: began, time: time, page: page, phased: true)
    }
    #expect(roll(-32, 1, bottom: false, began: true) == .pass)
    #expect(roll(-32, 1.5) == .pass)
    #expect(roll(-50, 1.6, momentum: true) == .pass)
    #expect(roll(-12, 1.7, began: true) == .consume)
    #expect(roll(-11, 1.8) == .consume)
    #expect(roll(-1, 1.9) == .switchPage(.inbox))
    // A long drag and its inertia cannot skip over the inbox after the animation.
    #expect(roll(-60, 2.5, page: .inbox) == .consume)
    #expect(roll(-60, 2.6, momentum: true, page: .inbox) == .consume)
    #expect(roll(-24, 2.7, began: true, page: .inbox) == .switchPage(.settings))
}

@Test func trackpadDoesNotCombineDifferentDirections() {
    var wheel = WheelGesture()
    func roll(_ x: Double, _ y: Double, _ time: Double) -> WheelGesture.Result {
        wheel.route(
            dx: x, dy: y, precise: true, atTop: true, atBottom: true, momentum: false,
            began: time == 1, time: time, page: .music, phased: true)
    }
    #expect(roll(-18, 0, 1) == .consume)
    #expect(roll(0, -12, 1.1) == .consume)
    #expect(roll(0, 15, 1.2) == .consume)
    #expect(roll(0, 9, 1.3) == .switchPage(.settings))
}

@Test func freshWheelAtTopTurnsImmediately() {
    var wheel = WheelGesture()
    #expect(
        wheel.route(
            dx: 0, dy: 1, precise: false, atTop: true, atBottom: false, momentum: false, began: false,
            time: 1, page: .tasks) == .switchPage(.music))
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
    try await Task.sleep(for: .milliseconds(60))
    #expect(count == 0)
    grace.cancel()
    try await Task.sleep(for: .milliseconds(220))
    #expect(count == 0)
    pressed = true
    leave()
    await grace.pending?.value
    #expect(count == 0)
    pressed = false
    inside = true
    leave()
    await grace.pending?.value
    #expect(count == 0)
    inside = false
    let exit = ContinuousClock.now
    leave()
    await grace.pending?.value
    #expect(count == 1)
    #expect(exit.duration(to: .now) >= .milliseconds(180))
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
    let position = CGRect(x: 514, y: 0, width: 58, height: 172)
    #expect(tabs.frame == position)
    #expect(panel.island.cover.frame == CGRect(x: 24, y: 24, width: 124, height: 124))
    tabs.tasksButton.performClick(nil)
    #expect(panel.island.surface == .tasks(0))
    #expect(tabs.frame == position)
    #expect(panel.island.cover.isHidden)
    #expect(tabs.meter.sublayers?.count == 3)
    let buttons = [tabs.musicButton, tabs.tasksButton, tabs.inboxButton, tabs.settingsButton]
    #expect(buttons.map { $0.frame.midY } == [32, 68, 104, 140])
    #expect(buttons.allSatisfy { tabs.bounds.contains($0.frame) && !$0.isHidden })
    #expect(tabs.inboxButton.image != nil && tabs.unreadDot.isHidden)
    tabs.musicButton.performClick(nil)
    #expect(panel.island.surface == .music)
    #expect(tabs.frame == position)
}

@MainActor @Test func spectrumStopsWithPlayback() throws {
    let spectrum = Spectrum()
    let accent = SpectrumColor.normalized(hue: 196)
    spectrum.show(at: .zero, playing: true, color: accent, mini: false)
    let bars = try #require(spectrum.sublayers)
    #expect(bars.count == 4)
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        #expect(bars.compactMap { $0.animation(forKey: "breath")?.duration } == [2.1, 1.7, 2.5, 1.9])
    }
    spectrum.show(at: .zero, playing: false, color: accent, mini: false)
    #expect(bars.allSatisfy { $0.animation(forKey: "breath") == nil })
}

@Test func brightAndDarkCoversShareAccentRange() throws {
    func sample(_ brightness: CGFloat) throws -> [CGFloat] {
        let context = try #require(
            CGContext(
                data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(gray: brightness, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        context.setFillColor(red: 0.1, green: 0.8, blue: 0.9, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 6, height: 12))
        let image = try #require(context.makeImage())
        return try #require(SpectrumColor.accent(image).components)
    }
    let light = try sample(1)
    let dark = try sample(0)
    #expect(light == dark)
    #expect(light[1] > light[0] && light[2] > light[0])
}
