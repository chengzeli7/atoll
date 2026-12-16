import AppKit
import Testing

@testable import Atoll
@testable import AtollCore

private func source(_ app: String, playing: Bool, item: String = "song") throws -> Track {
    let data = Data(
        #"{"bundleIdentifier":"\#(app)","contentItemIdentifier":"\#(item)","title":"\#(item)","playing":\#(playing),"durationMicros":220000000,"elapsedTimeMicros":42000000}"#
            .utf8)
    return try JSONDecoder().decode(Track.self, from: data)
}

@Test func videoStartOnlyRequestsTargetedPauseOnce() throws {
    var sources = MediaSources()
    let song = try source(Track.netEaseID, playing: true)
    let video = try source("com.google.Chrome", playing: true)
    #expect(sources.receive(song).isEmpty)
    #expect(sources.receive(video) == [.pauseNetEase])
    #expect(sources.receive(video).isEmpty)
    #expect(sources.primary?.isNetEase == true)
    #expect(sources.temporary?.session == video.session)
    #expect(sources.selected == .netEase)
    #expect(sources.snapshot(try source(Track.netEaseID, playing: false)).isEmpty)
    #expect(sources.primary?.playing == false)
    #expect(sources.primary?.playback().elapsed() == 42)
    #expect(sources.temporary?.playing == true)
    #expect(sources.anyPlaying)
}

@Test func startupDuringVideoStillPinsNetEaseFirst() throws {
    var sources = MediaSources()
    let video = try source("com.apple.Safari", playing: true)
    #expect(sources.receive(video).isEmpty)
    #expect(sources.current?.session == video.session)
    #expect(sources.snapshot(try source(Track.netEaseID, playing: true)) == [.pauseNetEase])
    #expect(sources.current?.isNetEase == true)
    #expect(sources.active == video.session)
    sources.select(.temporary)
    #expect(sources.current?.session == video.session)
    #expect(sources.primary?.isNetEase == true)
    sources.quitNetEase()
    #expect(!sources.dual && sources.current?.session == video.session)
    #expect(sources.resumePlan().isEmpty)
}

@Test func explicitResumeOrdersPauseThenPlayAndDropsStaleVideoFrames() throws {
    var sources = MediaSources()
    let song = try source(Track.netEaseID, playing: false)
    let video = try source("com.microsoft.edgemac", playing: true)
    _ = sources.receive(song)
    #expect(sources.receive(video).isEmpty)
    sources.select(.temporary)
    #expect(sources.resumePlan() == [.pauseTemporary(video.session), .playNetEase])
    sources.dismissTemporary()
    #expect(!sources.dual && sources.current?.session == song.session)
    #expect(sources.receive(video).isEmpty)
    #expect(sources.temporary == nil)
    _ = sources.receive(try source("com.microsoft.edgemac", playing: false))
    #expect(sources.temporary == nil)
    _ = sources.receive(try source(Track.netEaseID, playing: true))
    #expect(sources.receive(video) == [.pauseNetEase])
    #expect(sources.dual)
}

@Test func temporaryStopsAndClosesWithoutResumingMusic() throws {
    var sources = MediaSources()
    _ = sources.receive(try source(Track.netEaseID, playing: false))
    _ = sources.receive(try source("org.mozilla.firefox", playing: true))
    #expect(sources.receive(try source("org.mozilla.firefox", playing: false)).isEmpty)
    #expect(!sources.anyPlaying)
    #expect(sources.receive(nil).isEmpty)
    #expect(sources.primary?.playing == false && sources.temporary == nil)
    #expect(sources.resumePlan() == [.playNetEase])
}

@Test func disabledAutoPauseAndReplacement() throws {
    var sources = MediaSources()
    sources.autoPause = false
    _ = sources.receive(try source(Track.netEaseID, playing: true))
    #expect(sources.receive(try source("company.thebrowser.Browser", playing: true)).isEmpty)
    #expect(sources.dual)
    #expect(sources.resumePlan().isEmpty)
    sources.autoPause = true
    let newer = try source("com.google.Chrome", playing: true, item: "other")
    #expect(sources.receive(newer) == [.pauseNetEase])
    #expect(sources.temporary?.session == newer.session)
    #expect(sources.snapshot(newer).isEmpty)
    #expect(sources.primary?.isNetEase == true)
}

@Test func strictTransportAndFavoriteTitles() {
    for title in ["播放", "Play"] {
        #expect(NetEaseMenu.Transport.play.matches(title))
        #expect(!NetEaseMenu.Transport.pause.matches(title))
    }
    for title in ["暂停", "Pause"] {
        #expect(NetEaseMenu.Transport.pause.matches(title))
        #expect(!NetEaseMenu.Transport.play.matches(title))
    }
    for title in ["播放/暂停", "Play/Pause", "暂停全部", "Toggle"] {
        #expect(!NetEaseMenu.Transport.play.matches(title))
        #expect(!NetEaseMenu.Transport.pause.matches(title))
    }
    for title in ["喜欢歌曲", "喜欢", "Like", "Like Song"] {
        #expect(NetEaseMenu.liked(title: title, marked: false) == false)
    }
    for title in ["取消喜欢", "取消喜欢歌曲", "Unlike", "Unlike Song"] {
        #expect(NetEaseMenu.liked(title: title, marked: false) == true)
    }
}

@MainActor @Test func settingsSynchronizeAndStopTimers() throws {
    _ = NSApplication.shared
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let prefs = Preferences(folder: directory)
    let media = Media(favorites: Favorites(trusted: { false }))
    media.accept(try source(Track.netEaseID, playing: true))
    let panel = Panel(screen: try #require(NSScreen.screens.first), media: media, preferences: prefs)
    prefs.changed = { [weak panel] in panel?.refresh() }
    defer {
        panel.collapse()
        panel.close()
    }
    panel.expand()
    let frame = panel.frame
    #expect(media.favorites.monitoring)
    var granted = false
    panel.island.accessStatus = { granted }
    panel.island.pages.settingsButton.performClick(nil)
    let settings = panel.island.settings
    #expect(settings.monitoring)
    #expect(!settings.permission.isHidden)
    granted = true
    settings.update()
    #expect(settings.permission.isHidden)
    #expect(!media.favorites.monitoring)
    #expect(panel.island.surface == .settings && panel.frame == frame)
    #expect(prefs.autoPause && prefs.showPlayback)
    for toggle in [settings.playback, settings.pause] {
        toggle.state = .off
        _ = toggle.sendAction(toggle.action, to: toggle.target)
    }
    let saved = Preferences(folder: directory)
    #expect(!saved.autoPause && !saved.showPlayback)
    let menu = try #require(panel.island.menu)
    #expect(menu.item(at: 0)?.state == .off)
    menu.performActionForItem(at: 0)
    #expect(settings.playback.state == .on)
    panel.select(music: false)
    #expect(!settings.monitoring && !media.favorites.monitoring)
    panel.select(music: true)
    #expect(media.favorites.monitoring)
    panel.collapse()
    #expect(!media.favorites.monitoring && !settings.monitoring)
    #expect(panel.island.surface == .pill)
}

@Test func openPlayerReservesFirstPositionBeforePublishingMetadata() throws {
    var sources = MediaSources()
    sources.primaryRunning = true
    let video = try source("com.apple.Safari", playing: true)
    #expect(sources.receive(video).isEmpty)
    #expect(sources.dual)
    #expect(sources.current?.session == video.session)
    #expect(sources.resumePlan().isEmpty)
    sources.quitNetEase()
    #expect(!sources.dual)
}

@Test func resumeCannotPauseAnUnrelatedSession() throws {
    var sources = MediaSources()
    let song = try source(Track.netEaseID, playing: false)
    _ = sources.receive(song)
    _ = sources.receive(try source("com.apple.Safari", playing: true))
    _ = sources.receive(song)
    #expect(sources.resumePlan().isEmpty)
}

@MainActor @Test func deniedAccessKeepsBothSources() throws {
    let media = Media(favorites: Favorites(trusted: { false }), controlling: false)
    media.accept(try source(Track.netEaseID, playing: true))
    media.accept(try source("com.google.Chrome", playing: true))
    #expect(media.slots.primary?.playing == true)
    #expect(media.slots.temporary?.playing == true)
    #expect(!media.canSend)
    media.select(.temporary)
    #expect(media.canSend)
    media.select(.netEase)
    media.resumePrimary()
    #expect(media.slots.dual)
}

@Test func wheelExitsButNeverEntersSettings() {
    #expect(WheelGesture.exitSettings(delta: 1, momentum: false, available: true) == true)
    #expect(WheelGesture.exitSettings(delta: -1, momentum: false, available: true) == false)
    #expect(WheelGesture.exitSettings(delta: 1, momentum: false, available: false) == false)
    #expect(WheelGesture.exitSettings(delta: 1, momentum: true, available: true) == nil)
    #expect(WheelGesture.exitSettings(delta: 0, momentum: false, available: true) == nil)
}
