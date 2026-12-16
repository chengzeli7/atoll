import AppKit
import Testing

@testable import Atoll
@testable import AtollCore

// Opt-in, passive integration check. Never sends media commands or orders the window on screen.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["ATOLL_LIVE_BUNDLE"] != nil))
func liveEvents() async throws {
    _ = NSApplication.shared
    let environment = ProcessInfo.processInfo.environment
    let path = try #require(environment["ATOLL_LIVE_BUNDLE"])
    let bundle = try #require(Bundle(path: path))
    let media = Media()
    let panel = Panel(screen: try #require(NSScreen.screens.first), media: media)
    defer {
        media.changed = {}
        media.stop()
        panel.collapse()
        panel.close()
    }
    var songs = 0
    var events = 0
    var anchor: CGRect?
    var previousTitle: String?
    var withCover = 0
    media.changed = {
        panel.refresh()
        guard let title = media.track?.title else { return }
        if !panel.expanded { panel.expand() }
        if panel.island.surface != .music { panel.select(music: true) }
        if anchor == nil { anchor = panel.frame }
        if let previousTitle, title != previousTitle { songs += 1 }
        previousTitle = title
        events += 1
        if media.artwork != nil { withCover += 1 }
        #expect(panel.frame == anchor)
        #expect(panel.island.frame.size == Surface.music.size)
    }
    media.start(bundle: bundle)
    try await Task.sleep(for: .seconds(Double(environment["ATOLL_LIVE_SECONDS"] ?? "") ?? 30))
    print(
        "Live updates=\(events) titleChanges=\(songs) withCover=\(withCover), frame=\(String(describing: anchor))")
    #expect(events > 0)
}
