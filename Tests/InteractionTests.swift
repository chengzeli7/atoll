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
    #expect(roll(0, 1, 0) == .consume)
    #expect(roll(0, -1, 0.01) == .switchPage)
    #expect(roll(0, 1, 0.05, music: false) == .consume)
    #expect(roll(0, -1, 0.6, music: false) == .pass)
    #expect(roll(0, 1, 0.8, music: false, atTop: false) == .pass)
    #expect(roll(0, 1, 0.9, music: false) == .consume)
    #expect(roll(0, 1, 1.05, music: false) == .consume)
    #expect(roll(0, 1, 1.3, music: false) == .switchPage)
    #expect(roll(0, 40, 2, precise: true, began: true) == .consume)
    #expect(roll(-10, 2, 2.1, precise: true) == .consume)
    #expect(roll(-14, 1, 2.2, precise: true) == .switchPage)
    #expect(roll(-35, 1, 2.3, music: false, precise: true) == .consume)
    #expect(roll(-28, 1, 3, music: false, precise: true, momentum: true) == .consume)
    #expect(roll(1, 24, 3.4, music: false, atTop: false, precise: true, began: true) == .pass)
    #expect(roll(0, 19, 3.5, music: false, precise: true, momentum: true) == .pass)
    #expect(roll(24, -1, 4, music: false, precise: true, began: true) == .switchPage)
}

@Test func freshWheelAtTopTurnsImmediately() {
    var wheel = WheelGesture()
    #expect(
        wheel.route(
            dx: 0, dy: 1, precise: false, atTop: true, momentum: false, began: false,
            time: 1, music: false) == .switchPage)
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
    #expect(exit.duration(to: .now) >= .milliseconds(320))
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
    #expect(tabs.musicButton.frame == CGRect(x: 11, y: 46, width: 36, height: 36))
    #expect(tabs.tasksButton.frame == CGRect(x: 11, y: 88, width: 36, height: 36))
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
