import AppKit
import Testing

@testable import Atoll
@testable import AtollCore

@MainActor private func playingPanel(_ folder: URL) throws -> (Panel, Media) {
    _ = NSApplication.shared
    let media = Media()
    media.accept(try JSONDecoder().decode(Track.self, from: Data(#"{"title":"Track","playing":true}"#.utf8)))
    let panel = Panel(
        screen: try #require(NSScreen.screens.first), media: media, preferences: Preferences(folder: folder))
    return (panel, media)
}

private func scratch() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
}

@MainActor private func expectRail(_ panel: Panel, _ tab: PageSwitch.Tab?) {
    let rail = panel.island.pages
    #expect(rail.selected == tab || tab == nil)
    #expect(rail.thumbVisible == (tab != nil))
    if let tab { #expect(rail.thumbFrame == rail.frame(of: tab)) }
}

@MainActor @Test func gearClickReturnsToPreviousPage() throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (panel, _) = try playingPanel(folder)
    defer {
        panel.collapse()
        panel.close()
    }
    panel.expand()
    let rail = panel.island.pages
    #expect(panel.island.surface == .music)
    expectRail(panel, .music)
    rail.settingsButton.performClick(nil)
    #expect(panel.island.surface == .settings)
    expectRail(panel, .settings)
    rail.settingsButton.performClick(nil)
    #expect(panel.island.surface == .music)
    expectRail(panel, .music)
    rail.tasksButton.performClick(nil)
    expectRail(panel, .tasks)
    rail.settingsButton.performClick(nil)
    expectRail(panel, .settings)
    rail.settingsButton.performClick(nil)
    #expect(panel.island.surface == .tasks(0))
    expectRail(panel, .tasks)
    // Music → settings → tasks → music keeps the thumb on the selected tab.
    rail.musicButton.performClick(nil)
    rail.settingsButton.performClick(nil)
    rail.tasksButton.performClick(nil)
    expectRail(panel, .tasks)
    rail.musicButton.performClick(nil)
    expectRail(panel, .music)
}

@MainActor @Test func wheelNeverLeavesSettings() throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (panel, _) = try playingPanel(folder)
    defer {
        panel.collapse()
        panel.close()
    }
    panel.expand()
    panel.showSettings()
    for (dx, dy) in [(0, 30), (0, -30), (30, 0), (-30, 0)] as [(Int32, Int32)] {
        let cg = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0))
        let event = try #require(NSEvent(cgEvent: cg))
        #expect(panel.handleScroll(event, global: false))
        #expect(panel.island.surface == .settings)
    }
}

@MainActor @Test func reopeningLeavesSettings() throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (panel, _) = try playingPanel(folder)
    defer {
        panel.collapse()
        panel.close()
    }
    panel.expand()
    panel.select(music: false)
    panel.showSettings()
    #expect(panel.island.surface == .settings)
    panel.collapse()
    #expect(panel.island.surface == .pill)
    #expect(panel.island.pages.isHidden)
    panel.expand()
    #expect(panel.island.surface == .tasks(0))
    expectRail(panel, .tasks)
    panel.select(music: true)
    panel.showSettings()
    panel.collapse()
    panel.expand()
    #expect(panel.island.surface == .music)
    expectRail(panel, .music)
}

@MainActor @Test func motionTimingsStayCrisp() {
    #expect((0.24...0.28).contains(Island.pageDuration))
    #expect((0.24...0.28).contains(PageSwitch.switchDuration))
    #expect((0.28...0.32).contains(Panel.morphDuration))
    var wheel = WheelGesture()
    func roll(_ time: Double) -> WheelGesture.Result {
        wheel.route(dx: 0, dy: -1, precise: false, atTop: true, momentum: false, began: true, time: time, music: true)
    }
    #expect(roll(1) == .switchPage)
    #expect(roll(1.2) == .consume)
    #expect(roll(1.25) == .switchPage)
}

@MainActor @Test func interruptBurnsAfterShowing() async throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (panel, _) = try playingPanel(folder)
    defer { panel.close() }
    var inbox = AlertInbox()
    inbox.sync([Alert(id: "a1", source: "z3", priority: .interrupt, title: "构建完成", summary: "PR 已全绿")])
    var finished: [String] = []
    panel.alertFinished = { finished.append($0.id) }
    panel.alertDwell = .milliseconds(60)
    let taken = inbox.takeInterrupt()
    let alert = try #require(taken)
    #expect(panel.present(alert))
    #expect(panel.island.surface.isAlert && !panel.expanded)
    #expect(!panel.present(alert))
    panel.expand()
    #expect(panel.island.surface.isAlert)
    try await Task.sleep(for: .milliseconds(250))
    #expect(finished == ["a1"])
    #expect(panel.island.alert == nil)
    #expect(panel.island.surface == .pill)
    // The same id reappearing in the file is never shown again.
    inbox.sync([Alert(id: "a1", source: "z3", priority: .interrupt, title: "构建完成")])
    let again = inbox.takeInterrupt()
    #expect(again == nil && inbox.unread.isEmpty)
    // A tap dismisses immediately as well.
    #expect(panel.present(Alert(id: "a2", source: "feishu", priority: .interrupt, title: "新消息")))
    panel.island.tapAlert()
    #expect(finished == ["a1", "a2"] && panel.island.surface == .pill)
}

@MainActor @Test func unreadOpensOnceAndBadgeHides() throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (panel, _) = try playingPanel(folder)
    defer {
        panel.collapse()
        panel.close()
    }
    var inbox = AlertInbox()
    inbox.sync([
        Alert(id: "q1", source: "feishu", priority: .quiet, title: "周会纪要", summary: "张三分享了文档"),
        Alert(id: "q2", source: "z3", priority: .quiet, title: "Review 意见", summary: "两条建议"),
    ])
    var opened: [String] = []
    panel.unreadOpened = {
        opened.append($0.id)
        inbox.read($0.id)
    }
    panel.setUnread(inbox.unread)
    #expect(panel.island.surface == .unread(pill: true))
    let mark = panel.island.badgeCenter
    #expect(panel.island.overBadge(mark))
    #expect(!panel.island.overBadge(CGPoint(x: 20, y: 16)))
    panel.showInbox()
    #expect(panel.island.surface == .inbox(2))
    expectRail(panel, nil)
    #expect(!panel.island.inbox.isHidden && panel.island.inbox.rows.items.count == 2)
    let first = try #require(panel.island.inbox.rows.items.first)
    panel.island.inbox.rows.clicked(first)
    #expect(panel.island.surface == .inbox(1))
    #expect(panel.island.unread.count == 1 && inbox.unread.count == 1)
    let last = try #require(panel.island.inbox.rows.items.first)
    #expect(last.id != first.id)
    panel.island.inbox.rows.clicked(last)
    #expect(Set(opened) == ["q1", "q2"] && inbox.unread.isEmpty)
    #expect(panel.island.surface == .music)
    #expect(panel.island.inbox.isHidden)
    panel.collapse()
    #expect(panel.island.surface == .pill)
    inbox.sync([Alert(id: "q1", source: "feishu", priority: .quiet, title: "周会纪要")])
    #expect(inbox.unread.isEmpty)
}

@Test func alertFileFormatsAndCleanup() throws {
    let single = try #require(
        AlertFile.decode(
            Data(
                #"{"id":"x","source":"Feishu","priority":"interrupt","title":" 部署 ","summary":"ok","url":"https://example.com/a","createdAt":"2026-12-17T03:00:00Z"}"#
                    .utf8)))
    #expect(single.count == 1)
    #expect(single[0].source == "feishu" && single[0].priority == .interrupt && single[0].title == "部署")
    #expect(single[0].url?.absoluteString == "https://example.com/a")
    #expect(single[0].createdAt == Date(timeIntervalSince1970: 1_797_476_400))
    let batch = try #require(
        AlertFile.decode(
            Data(
                #"[{"id":"1","title":"A","createdAt":1797476400000},{"id":"1","title":"dup"},{"id":"2","title":""},{"id":"3","title":"C","url":"file:///etc/passwd","priority":"loud"},{"id":"4","title":"D","url":"lark://applink/chat"}]"#
                    .utf8)))
    #expect(batch.map(\.id) == ["1", "3", "4"])
    #expect(batch[0].createdAt == Date(timeIntervalSince1970: 1_797_476_400))
    #expect(batch[1].url == nil && batch[1].priority == .quiet)
    #expect(batch[2].url?.scheme == "lark")
    #expect(AlertFile.decode(Data(#"{"alerts":[{"id":"9","title":"N"}]}"#.utf8))?.map(\.id) == ["9"])
    #expect(AlertFile.decode(Data("not json".utf8)) == nil)

    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent(AlertFile.name)
    try Data(#"[{"id":"1","title":"A","extra":true},{"id":"2","title":"B"}]"#.utf8).write(to: file)
    #expect(try AlertFile.purge(["2"], at: file))
    #expect(AlertFile.decode(try Data(contentsOf: file))?.map(\.id) == ["1"])
    #expect(try !AlertFile.purge(["missing"], at: file))
    try Data(#"{"schema":1,"alerts":[{"id":"1","title":"A"}]}"#.utf8).write(to: file)
    #expect(try AlertFile.purge(["1"], at: file))
    let kept = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
    #expect(kept?["schema"] as? Int == 1 && (kept?["alerts"] as? [Any])?.isEmpty == true)
    try Data(#"{"id":"5","title":"single"}"#.utf8).write(to: file)
    #expect(try AlertFile.purge(["5"], at: file))
    #expect(AlertFile.decode(try Data(contentsOf: file)) == [])
    #expect(try !AlertFile.purge(["5"], at: folder.appendingPathComponent("absent.json")))
}

@Test func inboxReconcilesWithProducers() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var inbox = AlertInbox()
    let stale = inbox.sync(
        [
            Alert(id: "old", source: "z3", priority: .interrupt, title: "Old", createdAt: now.addingTimeInterval(-900)),
            Alert(id: "i1", source: "z3", priority: .interrupt, title: "One"),
            Alert(id: "i2", source: "z3", priority: .interrupt, title: "Two", createdAt: now),
            Alert(id: "q1", source: "feishu", priority: .quiet, title: "Q1", createdAt: now.addingTimeInterval(-60)),
            Alert(id: "q2", source: "feishu", priority: .quiet, title: "Q2", createdAt: now),
        ], now: now)
    #expect(stale == ["old"])
    #expect(inbox.pending.map(\.id) == ["i1", "i2"])
    #expect(inbox.unread.map(\.id) == ["q2", "q1"])
    let next = inbox.takeInterrupt()
    #expect(next?.id == "i1")
    // Producers removing an entry retract it; consumed ids never come back.
    inbox.sync(
        [
            Alert(id: "i1", source: "z3", priority: .interrupt, title: "One"),
            Alert(id: "q1", source: "feishu", priority: .quiet, title: "Q1"),
        ], now: now)
    #expect(inbox.pending.isEmpty)
    #expect(inbox.unread.map(\.id) == ["q1"])
    let read = inbox.read("q1")
    let reread = inbox.read("q1")
    #expect(read?.id == "q1" && reread == nil)
    inbox.sync([Alert(id: "q1", source: "feishu", priority: .quiet, title: "Q1")], now: now)
    #expect(inbox.unread.isEmpty)
}
