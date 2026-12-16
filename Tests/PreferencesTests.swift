import AppKit
import Testing

@testable import Atoll
@testable import AtollCore

@MainActor @Test func collapsedPlaybackPreference() throws {
    _ = NSApplication.shared
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("config.json")
    let preferences = Preferences(folder: folder)
    #expect(preferences.showPlayback)
    let media = Media()
    media.accept(try JSONDecoder().decode(Track.self, from: Data(#"{"title":"A","playing":true}"#.utf8)))
    let panel = Panel(screen: try #require(NSScreen.screens.first), media: media, preferences: preferences)
    defer {
        panel.collapse()
        panel.close()
    }
    preferences.changed = { [weak panel] in panel?.refresh() }
    #expect(panel.island.surface == .pill)
    let menu = try #require(panel.island.menu)
    #expect(menu.item(at: 0)?.state == .on)
    menu.performActionForItem(at: 0)
    #expect(menu.item(at: 0)?.state == .off)
    #expect(Preferences(folder: folder).showPlayback == false)
    #expect(panel.island.surface == .idle)
    #expect(panel.island.cover.isHidden)
    panel.expand()
    #expect(panel.island.surface == .music)
    panel.collapse()
    #expect(panel.island.surface == .idle)
    try Data(#"{"unrelated":23,"showPlaybackWhenCollapsed":false}"#.utf8).write(to: file)
    try preferences.toggle()
    let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
    #expect(object?["unrelated"] as? Int == 23)
    #expect(panel.island.surface == .pill)
    try Data("broken".utf8).write(to: file)
    #expect(throws: (any Error).self) { try preferences.toggle() }
    #expect(try String(contentsOf: file, encoding: .utf8) == "broken")
}

@Test func favoriteMenuTitles() {
    #expect(NetEaseMenu.liked(title: "喜欢歌曲", marked: false) == false)
    #expect(NetEaseMenu.liked(title: "喜欢歌曲", marked: true) == true)
    #expect(NetEaseMenu.liked(title: "取消喜欢", marked: false) == true)
    #expect(NetEaseMenu.liked(title: "取消喜欢歌曲", marked: false) == true)
    #expect(NetEaseMenu.liked(title: "下一首", marked: true) == nil)
}

@Test func albumDefinesArtworkIdentity() throws {
    func decode(_ album: String, _ id: Int) throws -> Track {
        try JSONDecoder().decode(
            Track.self,
            from: Data(
                #"{"title":"A","artist":"B","album":"\#(album)","contentItemIdentifier":"\#(id)"}"#.utf8))
    }
    let track = try decode("First", 1)
    #expect(try track.identity == decode("First", 2).identity)
    #expect(try track.identity != decode("Second", 1).identity)
}

@MainActor @Test func deniedFavoritesStayQuietAndRecheckTrust() throws {
    var allowed = false
    var checks = 0
    var updates = 0
    let favorites = Favorites {
        checks += 1
        return allowed
    }
    let song = try JSONDecoder().decode(
        Track.self,
        from: Data(
            #"{"title":"Track","bundleIdentifier":"com.netease.163music"}"#.utf8))
    favorites.changed = { updates += 1 }
    favorites.refresh(song)
    #expect(!favorites.needsAccess)
    for _ in 0..<5 {
        favorites.toggle(song) { Issue.record("Denied favorite must not invoke a transport command") }
    }
    #expect(favorites.needsAccess)
    #expect(updates == 1)
    #expect(checks == 6)
    #expect(!favorites.busy)
    allowed = true
    favorites.refresh(song, force: true)
    #expect(!favorites.needsAccess)
    #expect(favorites.message == nil)
    #expect(checks == 7)
}
