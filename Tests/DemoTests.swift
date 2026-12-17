import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Atoll
@testable import AtollCore

/// Records the README demo frame by frame from the real panel and island views.
/// Runs only when `ATOLL_DEMO_DIR` is set (see `Scripts/record-demo.sh`). Never reads the display.
@MainActor @Test func recordDemo() async throws {
    guard let directory = ProcessInfo.processInfo.environment["ATOLL_DEMO_DIR"] else { return }
    _ = NSApplication.shared
    let output = URL(fileURLWithPath: directory)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let config = FileManager.default.temporaryDirectory.appendingPathComponent("atoll-demo-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: config) }

    let media = Media(favorites: Favorites(trusted: { false }))
    let panel = Panel(
        screen: try #require(NSScreen.screens.first), media: media, preferences: Preferences(folder: config))
    defer { panel.close() }
    let island = panel.island
    // A flat top edge keeps the demo identical on every Mac, notched or not.
    island.hardwareWidth = 0
    island.safeTop = 0
    island.accessStatus = { true }

    let art = DemoArt.cover()
    func play(liked: Bool, elapsed: Double) throws {
        let payload: [String: Any] = [
            "bundleIdentifier": "com.spotify.client", "playing": true,
            "title": "Midnight Signal", "artist": "Kairo", "album": "Low Tide Radio",
            "durationMicros": 214_000_000, "elapsedTimeMicros": elapsed * 1e6, "playbackRate": 1,
            "isLiked": liked, "artworkData": art.base64EncodedString(),
            "supportedCommands": [0, 1, 2, 4, 5, 24, 106].map { ["id": $0, "enabled": true] },
        ]
        media.accept(try JSONDecoder().decode(Track.self, from: JSONSerialization.data(withJSONObject: payload)))
        panel.refresh()
    }
    try play(liked: false, elapsed: 83)
    let limit = ContinuousClock.now.advanced(by: .seconds(3))
    while media.artwork == nil && ContinuousClock.now < limit { try await Task.sleep(for: .milliseconds(10)) }
    #expect(media.artwork != nil)
    panel.setTasks(
        try #require(
            TodoFile.decode(
                Data(
                    """
                    {"schemaVersion":1,"items":[
                      {"id":"1","title":"PR #142 ready to merge","bucket":"needs_you","status":"Review","source":"GitHub"},
                      {"id":"2","title":"Deploy preview build","bucket":"working","source":"CI","progress":0.64},
                      {"id":"3","title":"Sync OpenAPI schema","bucket":"waiting","status":"Watching","source":"Agent"}]}
                    """.utf8))))
    panel.refresh()
    try await Task.sleep(for: .milliseconds(900))
    #expect(island.surface == .pill)

    let interrupt = Alert(
        id: "build", source: "github", priority: .interrupt, title: "Build Ready", summary: "PR #142 passed all checks")
    let quiet = Alert(
        id: "notes", source: "github", priority: .quiet, title: "Release notes drafted", summary: "v0.9.1")
    // Seconds into the clip, matched to the five scenes of the README storyboard.
    let script: [(Double, () throws -> Void)] = [
        (1.2, { #expect(panel.present(interrupt)) }),  // the alert dwells for the real 2.5 s, then folds back
        (4.2, { panel.expand() }),
        (5.5, { try play(liked: true, elapsed: media.clock.elapsed()) }),
        (6.9, { panel.select(music: false) }),
        (9.3, { panel.showSettings() }),
        (10.5, {
            island.unread = [quiet]
            panel.collapse()
        }),
        (11.7, { panel.setUnread([]) }),
    ]
    let fps = 24.0
    let total = 12.2
    let recorder = DemoRecorder(panel: panel, output: output)
    let start = ContinuousClock.now
    var step = 0
    var late = 0.0
    for index in 0..<Int(total * fps) {
        let time = Double(index) / fps
        while step < script.count && script[step].0 <= time {
            try script[step].1()
            step += 1
        }
        try await Task.sleep(until: start.advanced(by: .seconds(time)), clock: .continuous)
        let lag = start.duration(to: .now) / .seconds(1) - time
        late = max(late, lag)
        try recorder.capture(index)
        if index == Int(2.5 * fps) { #expect(island.surface.isAlert) }
        if index == Int(6.0 * fps) { #expect(island.surface == .music) }
        if index == Int(8.5 * fps) { #expect(island.surface == .tasks(3)) }
        if index == Int(10.0 * fps) { #expect(island.surface == .settings) }
        if index == Int(11.2 * fps) { #expect(island.surface == .unread(pill: true)) }
    }
    recorder.finish()
    #expect(island.surface == .pill)
    print("Demo frames=\(Int(total * fps)) fps=\(fps) max-lag=\(String(format: "%.3f", late))s dir=\(directory)")
}

/// Composites the presentation tree of the panel onto a quiet desktop backdrop.
@MainActor private final class DemoRecorder {
    static let size = CGSize(width: 720, height: 233)
    static let scale: CGFloat = 2
    private let panel: Panel
    private let output: URL
    private let backdrop = DemoArt.backdrop(size: DemoRecorder.size, scale: DemoRecorder.scale)
    private let writer = DispatchQueue(label: "atoll.demo.writer")

    init(panel: Panel, output: URL) {
        self.panel = panel
        self.output = output
    }

    func capture(_ index: Int) throws {
        let root = try #require(panel.contentView)
        root.layoutSubtreeIfNeeded()
        root.displayIfNeeded()
        let layer = try #require(root.layer)
        let shown = layer.presentation() ?? layer
        // CALayer.render(in:) ignores masks, so clip with the live (spring-animated) silhouette ourselves.
        let silhouette = layer.mask as? CAShapeLayer
        let path = (silhouette?.presentation() ?? silhouette)?.path
        let width = Int(Self.size.width * Self.scale)
        let height = Int(Self.size.height * Self.scale)
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue))
        context.interpolationQuality = .high
        context.draw(backdrop, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: Self.scale, y: Self.scale)
        context.translateBy(x: (Self.size.width - shown.bounds.width) / 2, y: Self.size.height)
        context.scaleBy(x: 1, y: -1)
        if let path {
            context.addPath(path)
            context.clip()
        }
        shown.render(in: context)
        let image = try #require(context.makeImage())
        let url = output.appendingPathComponent(String(format: "frame_%04d.png", index))
        writer.async {
            guard let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
            else { return }
            CGImageDestinationAddImage(file, image, nil)
            CGImageDestinationFinalize(file)
        }
    }

    func finish() { writer.sync {} }
}

/// Self-drawn demo artwork: no photos, no real album covers.
@MainActor private enum DemoArt {
    static func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(
            srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    static func cover() -> Data {
        let side = 512
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let full = CGFloat(side)
        let night = CGGradient(
            colorsSpace: space, colors: [color(0x2A1B5C), color(0x151238), color(0x070A1C)] as CFArray,
            locations: [0, 0.55, 1])!
        context.drawLinearGradient(
            night, start: CGPoint(x: full * 0.8, y: full), end: CGPoint(x: full * 0.2, y: 0),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        let sun = CGPoint(x: full * 0.5, y: full * 0.56)
        let glow = CGGradient(
            colorsSpace: space, colors: [color(0xFF7A9A, 0.55), color(0x8C4BFF, 0.18), color(0x8C4BFF, 0)] as CFArray,
            locations: [0, 0.45, 1])!
        context.drawRadialGradient(
            glow, startCenter: sun, startRadius: 0, endCenter: sun, endRadius: full * 0.46, options: [])
        context.saveGState()
        context.addEllipse(in: CGRect(x: sun.x - full * 0.17, y: sun.y - full * 0.17, width: full * 0.34, height: full * 0.34))
        context.clip()
        let disc = CGGradient(
            colorsSpace: space, colors: [color(0xFFC07A), color(0xFF5E8A), color(0xB43CC8)] as CFArray,
            locations: [0, 0.5, 1])!
        context.drawLinearGradient(
            disc, start: CGPoint(x: sun.x, y: sun.y + full * 0.17), end: CGPoint(x: sun.x, y: sun.y - full * 0.17),
            options: [])
        context.restoreGState()
        // Horizon: a dark sea with thin scan lines that widen toward the viewer.
        context.setFillColor(color(0x070A1C, 0.92))
        context.fill(CGRect(x: 0, y: 0, width: full, height: full * 0.44))
        context.setFillColor(color(0xFF8FB1, 0.55))
        var y = full * 0.44
        var gap: CGFloat = 6
        while y > 0 {
            context.fill(CGRect(x: 0, y: y - 1.5, width: full, height: 1.5))
            y -= gap
            gap *= 1.32
            context.setFillColor(color(0xB98CFF, max(0.1, 0.42 - (full * 0.44 - y) / full)))
        }
        context.setStrokeColor(color(0xFFFFFF, 0.16))
        context.setLineWidth(2)
        context.strokeEllipse(in: CGRect(x: sun.x - full * 0.26, y: sun.y - full * 0.26, width: full * 0.52, height: full * 0.52))
        let image = context.makeImage()!
        let data = NSMutableData()
        let file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(file, image, nil)
        CGImageDestinationFinalize(file)
        return data as Data
    }

    /// Dark desktop with a faint menu bar; the island hangs from the top edge in the middle.
    static func backdrop(size: CGSize, scale: CGFloat) -> CGImage {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let context = NSGraphicsContext.current!.cgContext
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let base = CGGradient(
            colorsSpace: space, colors: [color(0x1A1D27), color(0x10131B), color(0x0A0C12)] as CFArray,
            locations: [0, 0.5, 1])!
        context.drawLinearGradient(base, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: 0, y: 0), options: [])
        for (center, radius, hex, alpha) in [
            (CGPoint(x: size.width * 0.22, y: -20), 260.0, UInt32(0x24375E), 0.42),
            (CGPoint(x: size.width * 0.84, y: 10), 230.0, UInt32(0x3A2A5E), 0.32),
        ] {
            let glow = CGGradient(
                colorsSpace: space, colors: [color(hex, alpha), color(hex, 0)] as CFArray, locations: [0, 1])!
            context.drawRadialGradient(
                glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
        }
        let bar: CGFloat = 24
        context.setFillColor(color(0x000000, 0.28))
        context.fill(CGRect(x: 0, y: size.height - bar, width: size.width, height: bar))
        context.setFillColor(color(0xFFFFFF, 0.05))
        context.fill(CGRect(x: 0, y: size.height - bar - 0.5, width: size.width, height: 0.5))
        let mid = size.height - bar / 2
        func text(_ string: String, _ x: CGFloat, weight: NSFont.Weight = .regular, alpha: CGFloat, right: Bool = false)
            -> CGFloat
        {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12.5, weight: weight), .foregroundColor: NSColor(white: 1, alpha: alpha),
            ]
            let width = (string as NSString).size(withAttributes: attributes).width
            let origin = right ? x - width : x
            (string as NSString).draw(at: CGPoint(x: origin, y: mid - 8), withAttributes: attributes)
            return right ? origin : origin + width
        }
        func symbol(_ name: String, _ x: CGFloat, size: CGFloat, alpha: CGFloat) -> CGFloat {
            guard
                let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                    .withSymbolConfiguration(
                        .init(pointSize: size, weight: .medium)
                            .applying(.init(paletteColors: [NSColor(white: 1, alpha: alpha)])))
            else { return x }
            let rect = CGRect(
                x: x - image.size.width, y: mid - image.size.height / 2, width: image.size.width,
                height: image.size.height)
            image.draw(in: rect)
            return rect.minX
        }
        _ = symbol("apple.logo", 30, size: 13, alpha: 0.62)
        var x = text("Finder", 44, weight: .semibold, alpha: 0.62) + 18
        for item in ["File", "Edit", "View"] { x = text(item, x, alpha: 0.46) + 18 }
        var right = text("Thu 9:41 AM", size.width - 16, alpha: 0.58, right: true) - 14
        right = symbol("magnifyingglass", right, size: 11.5, alpha: 0.5) - 14
        right = symbol("wifi", right, size: 12, alpha: 0.5) - 14
        _ = symbol("battery.75percent", right, size: 13, alpha: 0.5)
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage!
    }
}
