import AppKit
import Testing

@testable import Atoll
@testable import AtollCore

private func solid(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, alpha: CGFloat = 1, mark: Bool = false) throws
    -> Data
{
    let context = try #require(
        CGContext(
            data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(red: red, green: green, blue: blue, alpha: alpha)
    context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
    if mark {
        context.setFillColor(red: 0.85, green: 0.2, blue: 0.3, alpha: 1)
        context.fill(CGRect(x: 16, y: 16, width: 32, height: 32))
    }
    let image = try #require(context.makeImage())
    let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    return png
}

private func track(_ json: String) throws -> Track {
    try JSONDecoder().decode(Track.self, from: Data(json.utf8))
}

@Test func blankArtistNeverLeadsWithDot() {
    let caption = Caption(title: "孔雀", artist: "   \n", source: "网易云音乐", playing: true)
    #expect(caption.title == "孔雀")
    #expect(caption.artist.isEmpty)
    #expect(caption.detail == "网易云音乐")
    #expect(!caption.placeholder)
    let full = Caption(title: " 孔雀 ", artist: " 象乐队 ", source: "网易云音乐", playing: true)
    #expect(full.title == "孔雀")
    #expect(full.artist == "象乐队")
    #expect(full.detail == " · 网易云音乐")
    #expect(Caption(title: "孔雀", artist: "象乐队", source: "", playing: true).detail.isEmpty)
}

@Test func blankTitleFallsBackToCalmDefault() {
    let paused = Caption(title: "  ", artist: " ", source: "网易云音乐", playing: false)
    #expect(paused.placeholder)
    #expect(paused.title == "网易云音乐")
    #expect(paused.artist == "暂无播放曲目")
    #expect(paused.detail.isEmpty)
    #expect(Caption(title: nil, artist: nil, source: "", playing: false).title == "音乐")
    #expect(Caption(title: "", artist: "x", source: "网易云音乐", playing: true).artist == "正在播放")
}

@Test func whitePlaceholderArtworkIsBlank() throws {
    #expect(try #require(Artwork(try solid(1, 1, 1))).blank)
    #expect(try #require(Artwork(try solid(0.99, 0.99, 0.985))).blank)
    #expect(try #require(Artwork(try solid(0, 0, 0, alpha: 0))).blank)
    #expect(try #require(Artwork(try solid(1, 1, 1, mark: true))).blank == false)
    #expect(try #require(Artwork(try solid(0.1, 0.1, 0.12))).blank == false)
    #expect(try #require(Artwork(try solid(0.9, 0.85, 0.6))).blank == false)
}

@MainActor @Test func whiteCoverAndBlankTitleUseDarkCard() async throws {
    _ = NSApplication.shared
    let media = Media(favorites: Favorites(trusted: { false }))
    let panel = Panel(screen: try #require(NSScreen.screens.first), media: media)
    defer {
        panel.collapse()
        panel.close()
    }
    let white = try solid(1, 1, 1).base64EncodedString()
    media.accept(
        try track(
            #"{"bundleIdentifier":"com.netease.163music","title":"孔雀","artist":" ","playing":true,"artworkData":"\#(white)"}"#
        ))
    // Decoding runs off the main actor; give it time to land before checking the fallback.
    try await Task.sleep(for: .milliseconds(600))
    #expect(media.artwork == nil)
    #expect(panel.island.artwork == nil)
    panel.expand()
    #expect(panel.island.surface == .music)
    #expect(panel.island.cover.contents == nil)
    #expect(!panel.island.wave.isHidden)

    media.accept(try track(#"{"bundleIdentifier":"com.netease.163music","title":"  ","playing":true}"#))
    panel.island.refresh(.music)
    #expect(panel.island.caption.placeholder)
    #expect(panel.island.artwork == nil)
    #expect(panel.island.cover.contents == nil)
    #expect(panel.island.wave.isHidden)
}

@MainActor @Test func idleUntitledMusicOpensTasks() throws {
    _ = NSApplication.shared
    let media = Media(favorites: Favorites(trusted: { false }))
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let panel = Panel(
        screen: try #require(NSScreen.screens.first), media: media, preferences: Preferences(folder: folder))
    defer {
        panel.collapse()
        panel.close()
    }
    media.accept(try track(#"{"bundleIdentifier":"com.netease.163music","title":" ","playing":false}"#))
    panel.expand()
    #expect(panel.island.surface == .tasks(0))
    // The rail still reaches the quiet default card on demand.
    panel.island.pages.musicButton.performClick(nil)
    #expect(panel.island.surface == .music)
    #expect(panel.island.caption.placeholder)
    panel.collapse()
    media.accept(try track(#"{"bundleIdentifier":"com.netease.163music","title":"孔雀","playing":true}"#))
    panel.expand()
    #expect(panel.island.surface == .music)
}
