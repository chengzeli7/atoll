import AppKit
import Testing

@testable import Atoll
@testable import AtollCore

private func document(_ rows: String) -> Data {
    Data(#"{"schemaVersion":1,"items":[\#(rows)]}"#.utf8)
}

private func track(_ title: String, playing: Bool = true) throws -> Track {
    let bytes = Data(
        #"{"type":"data","diff":false,"payload":{"title":"\#(title)","artist":"Atoll","playing":\#(playing),"durationMicros":160000000,"elapsedTimeMicros":11500000,"timestampEpochMicros":2000000,"playbackRate":1,"supportedCommands":[{"id":24,"enabled":true}]}}"#
            .utf8)
    return try JSONDecoder().decode(Event.self, from: bytes).payload
}

@Test func interpolation() {
    let now = ContinuousClock.now
    let clock = Playback(elapsed: 10, duration: 30, rate: 1.5, playing: true, age: 2, now: now)
    #expect(clock.elapsed(at: now.advanced(by: .milliseconds(500))) == 13.75)
    #expect(clock.elapsed(at: now.advanced(by: .seconds(30))) == 30)
    #expect(clock.elapsed(at: now.advanced(by: .seconds(-30))) == 0)
}

@Test func pausedClock() {
    let now = ContinuousClock.now
    let clock = Playback(elapsed: 5, duration: 90, rate: 1, playing: false, age: 40, now: now)
    #expect(clock.elapsed(at: now.advanced(by: .seconds(120))) == 5)
    #expect(Playback(elapsed: 7, duration: 8, rate: 0, playing: true, age: 600).elapsed() == 7)
}

@Test func microsAndCapabilities() throws {
    let sample = try track("Title")
    #expect(sample.playback(date: Date(timeIntervalSince1970: 3.5)).base == 13)
    #expect(sample.supports(24))
    #expect(!sample.supports(106))
}

@Test func staleCoverAfterRapidChange() {
    var generation = Generation()
    let tokens = (0..<20).map { _ in generation.advance() }
    #expect(tokens.reversed().filter { generation.accepts($0) } == [20])
    generation.advance()
    #expect(!generation.accepts(20))
}

@Test func geometry() {
    let left = CGRect(x: -1920, y: 220, width: 1920, height: 1080)
    let upper = CGRect(x: 12, y: 1080, width: 1728, height: 1117)
    for screen in [left, upper] {
        for mode in [Surface.idle, .pill, .music, .tasks(0), .tasks(4), .tasks(10)] {
            let frame = mode.frame(on: screen)
            #expect(frame.midX == screen.midX)
            #expect(frame.maxY == screen.maxY)
            if mode.expanded { #expect(frame.width == 572) }
        }
    }
    #expect(Surface.idle.size == CGSize(width: 184, height: 31))
    #expect(Surface.pill.size == CGSize(width: 236, height: 32))
    #expect(Surface.tasks(0).size.height == 172)
    #expect(Surface.tasks(4).size.height == 172)
    #expect(Surface.tasks(5).size.height == 172)
    #expect(Surface.music.size.height == 172)
}

@Test func schemaRecovery() throws {
    #expect(TodoFile.decode(Data("broken".utf8)) == nil)
    #expect(TodoFile.decode(document("{}")) == nil)
    #expect(TodoFile.decode(document("")) == [])
    #expect(TodoFile.decode(Data(#"{"schemaVersion":2,"items":[]}"#.utf8)) == nil)
    let row = #"{"id":"x","title":"ok","bucket":"working","action":{"type":"shell","target":"test"}}"#
    let items = try #require(TodoFile.decode(document(row + ",null,{}," + row)))
    #expect(items.count == 1)
    #expect(items.first?.action?.destination == nil)
}

@Test func sortingAndHold() throws {
    let items = try #require(
        TodoFile.decode(
            document(
                """
                {"id":"w","title":"low","bucket":"waiting","priority":1},
                {"id":"a","title":"first","bucket":"working","priority":1,"updatedAt":"2026-12-16T17:00:00+08:00"},
                {"id":"b","title":"new","bucket":"working","priority":1,"updatedAt":"2026-12-16T09:00:00.250Z"},
                {"id":"c","title":"later","bucket":"working","priority":4},
                {"id":"d","title":"finished","bucket":"done"},
                {"id":"n","title":"decision","bucket":"needs_you","priority":1},
                {"id":"t","title":"due","bucket":"waiting","priority":2,"dueAt":"2026-12-16T09:59:30Z"}
                """)))
    let now = try Date("2026-12-16T09:00:00Z", strategy: .iso8601)
    #expect(Todo.ordered(items, now: now).map(\.id) == ["n", "t", "b", "a", "c", "w"])
    var list = TodoList()
    list.replace(items)
    let first = try #require(list.visible.first)
    list.frozen = true
    list.replace([])
    #expect(list.visible.first == first)
    #expect(!list.current(first))
    list.frozen = false
    #expect(list.visible.isEmpty)
}

@Test func atomicReplacements() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let (stream, continuation) = AsyncStream.makeStream(of: String.self)
    let watcher = try DirectoryWatch(folder: folder) { items in
        if let id = items.first?.id { continuation.yield(id) }
    }
    defer { withExtendedLifetime(watcher) { continuation.finish() } }
    let timeout = Task {
        try await Task.sleep(for: .seconds(3))
        continuation.finish()
    }
    defer { timeout.cancel() }
    let target = folder.appendingPathComponent("todos.json")
    for id in ["1", "2", "3"] {
        try Data("{".utf8).write(to: target, options: .atomic)
        try await Task.sleep(for: .milliseconds(25))
        let start = ContinuousClock.now
        try document(#"{"id":"\#(id)","title":"ok","bucket":"working"}"#).write(to: target, options: .atomic)
        let value = await stream.first { $0 == id }
        let latency = start.duration(to: .now)
        print("Atomic update \(id): \(latency)")
        #expect(value == id)
        #expect(latency < .milliseconds(100))
    }
}

@MainActor @Test func panelLifecycle() throws {
    _ = NSApplication.shared
    let screen = try #require(NSScreen.screens.first)
    let media = Media()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let panel = Panel(screen: screen, media: media, preferences: Preferences(folder: folder))
    defer { panel.close() }
    media.changed = { [weak panel] in panel?.refresh() }
    #expect(!panel.canBecomeKey && !panel.canBecomeMain)
    #expect(panel.island.surface == .idle)
    panel.expand()
    #expect(panel.island.surface == .tasks(0))
    panel.collapse()
    media.accept(try track("First"))
    #expect(panel.island.surface == .pill)
    panel.expand()
    #expect(panel.island.surface == .music)
    #expect(panel.island.scrubber.ticking)
    media.accept(try track("First", playing: false))
    #expect(!panel.island.scrubber.ticking)
    let frame = panel.frame
    for i in 0..<20 {
        media.accept(try track(String(repeating: "Long title ", count: i + 1)))
        #expect(panel.frame == frame)
        #expect(panel.island.frame.size == Surface.music.size)
    }
    panel.select(music: false)
    #expect(!panel.island.scrubber.ticking)
    panel.collapse()
    panel.expand()
    #expect(panel.island.surface == .tasks(0))
    panel.select(music: true)
    media.accept(nil)
    #expect(panel.island.surface == .tasks(0))
    panel.collapse()
}

@Test func destinations() throws {
    func url(_ type: String, _ target: String) throws -> URL? {
        let input = Data(#"{"type":"\#(type)","target":"\#(target)"}"#.utf8)
        return try JSONDecoder().decode(Todo.Action.self, from: input).destination
    }
    #expect(try url("url", "https://example.org")?.host == "example.org")
    #expect(try url("deeplink", "t3code://threads/focus")?.scheme == "t3code")
    #expect(try url("url", "file:///tmp/local") == nil)
    #expect(try url("deeplink", "file:///tmp/local") == nil)
    #expect(try url("none", "https://example.org") == nil)
}

@MainActor @Test func notchContour() {
    for page in [Surface.idle, .pill, .music, .tasks(5)] {
        let width = page.size.width + page.ear * 2
        let shape = Panel.path(page, in: width)
        #expect(shape.boundingBoxOfPath.width == width)
        #expect(shape.contains(CGPoint(x: page.ear * 0.8, y: 0.5)))
        #expect(!shape.contains(CGPoint(x: page.ear * 0.5, y: page.ear)))
        #expect(!shape.contains(CGPoint(x: page.ear, y: page.size.height - 1)))
        #expect(shape.contains(CGPoint(x: width * 0.5, y: page.size.height - 1)))
    }
}

@MainActor @Test func thumbnailRace() async throws {
    let bitmap = try #require(
        NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 512, pixelsHigh: 256,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
    // Opaque colored pixels: transparent or white frames now count as blank placeholder covers.
    let pixels = try #require(bitmap.bitmapData)
    for offset in stride(from: 0, to: bitmap.bytesPerRow * bitmap.pixelsHigh, by: 4) {
        (pixels[offset], pixels[offset + 1], pixels[offset + 2], pixels[offset + 3]) = (40, 90, 160, 255)
    }
    let png = try #require(bitmap.representation(using: .png, properties: [:]))
    func song(_ title: String) throws -> Track {
        try JSONDecoder().decode(
            Track.self, from: Data(#"{"title":"\#(title)","artworkData":"\#(png.base64EncodedString())"}"#.utf8))
    }
    let media = Media()
    media.accept(try song("A"))
    let deadline = ContinuousClock.now.advanced(by: .seconds(2))
    while media.artwork == nil && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
    #expect(media.artwork?.image.width == 248)
    #expect(media.artwork?.image.height == 124)
    let original = try #require(media.artwork?.image)
    for frame in [
        #"{"title":"A","contentItemIdentifier":"new-id"}"#,
        #"{"title":"A","artworkData":""}"#,
        #"{"title":"A","artworkData":null}"#,
        #"{"title":"A","artworkData":"YmFk"}"#,
    ] {
        media.accept(try JSONDecoder().decode(Track.self, from: Data(frame.utf8)))
        #expect(media.artwork?.image === original)
    }
    try await Task.sleep(for: .milliseconds(510))
    #expect(media.artwork?.image === original)
    media.accept(try song("B"))
    try await Task.sleep(for: .milliseconds(540))
    let replacement = try #require(media.artwork?.image)
    #expect(replacement !== original)
    media.accept(try song("Transient"))
    media.accept(try track("C"))
    try await Task.sleep(for: .milliseconds(180))
    #expect(media.artwork?.image === replacement)
    try await Task.sleep(for: .milliseconds(400))
    #expect(media.artwork == nil)
}
