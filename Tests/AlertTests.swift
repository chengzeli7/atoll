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

@MainActor private func expectRail(_ panel: Panel, _ tab: PageSwitch.Tab) {
    let rail = panel.island.pages
    #expect(rail.selected == tab)
    #expect(!rail.isHidden && rail.thumbFrame == rail.frame(of: tab))
    #expect(rail.inboxButton.isAccessibilitySelected() == (tab == .inbox))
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

@MainActor private func wheelEvent(_ dy: Int32, at seconds: Double) throws -> NSEvent {
    let cg = try #require(
        CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: dy, wheel2: 0, wheel3: 0))
    cg.timestamp = UInt64(seconds * 1_000_000_000)
    return try #require(NSEvent(cgEvent: cg))
}

@MainActor private func scroll(_ panel: Panel, _ dy: Int32, at seconds: Double) throws {
    let event = try wheelEvent(dy, at: seconds)
    #expect(panel.handleScroll(event, global: false))
}

@MainActor @Test func wheelCyclesThroughAllFourPagesInBothDirections() throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (panel, _) = try playingPanel(folder)
    defer {
        panel.collapse()
        panel.close()
    }
    panel.expand()
    let settings = panel.island.settings
    try scroll(panel, -30, at: 1)
    expectRail(panel, .tasks)
    try scroll(panel, -30, at: 1.5)
    expectRail(panel, .inbox)
    #expect(panel.island.surface == .inbox(0))
    try scroll(panel, -30, at: 2)
    expectRail(panel, .settings)
    #expect(settings.section == .system && settings.status.sampling)
    try scroll(panel, -30, at: 2.1)
    expectRail(panel, .settings)
    try scroll(panel, -30, at: 3)
    expectRail(panel, .music)
    #expect(!settings.status.sampling)
    try scroll(panel, 30, at: 4)
    expectRail(panel, .settings)
    settings.generalTab.performClick(nil)
    try scroll(panel, 30, at: 5)
    expectRail(panel, .inbox)
    try scroll(panel, 30, at: 5.5)
    expectRail(panel, .tasks)
    #expect(!settings.monitoring && !settings.status.sampling)
    try scroll(panel, 30, at: 6)
    expectRail(panel, .music)
}

@MainActor @Test func longTaskListScrollsBeforePaging() throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (panel, _) = try playingPanel(folder)
    defer {
        panel.collapse()
        panel.close()
    }
    let tasks = try (1...12).map { id in
        try JSONDecoder().decode(Todo.self, from: Data(#"{"id":"\#(id)","title":"Item","bucket":"waiting"}"#.utf8))
    }
    panel.setTasks(tasks)
    panel.expand()
    panel.select(music: false)
    let list = try #require(panel.island.scrollingList as? TaskScroll)
    // Move the real clip view directly. Synthetic wheel events have no window for live scrolling.
    func move(to y: CGFloat) {
        list.contentView.scroll(to: CGPoint(x: 0, y: y))
        list.reflectScrolledClipView(list.contentView)
    }
    #expect(try panel.wheelAction(wheelEvent(-30, at: 1)) == .pass)
    move(to: 30)
    #expect(try panel.wheelAction(wheelEvent(30, at: 1.3)) == .pass)
    #expect(try panel.wheelAction(wheelEvent(-30, at: 1.6)) == .pass)
    move(to: list.rows.bounds.height - list.contentView.bounds.height)
    #expect(try panel.wheelAction(wheelEvent(-30, at: 1.7)) == .pass)
    expectRail(panel, .tasks)
    try scroll(panel, -30, at: 2)
    expectRail(panel, .inbox)
    try scroll(panel, 30, at: 2.5)
    expectRail(panel, .tasks)
    panel.setTasks(Array(tasks.prefix(1)))
    try scroll(panel, -30, at: 3)
    expectRail(panel, .inbox)
}

@MainActor @Test func settingsCanScrollToMusicWithoutAMediaSession() throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let panel = Panel(screen: try #require(NSScreen.screens.first), media: Media(), preferences: Preferences(folder: folder))
    defer {
        panel.collapse()
        panel.close()
    }
    panel.expand()
    panel.showSettings()
    try scroll(panel, -30, at: 1)
    panel.refresh()
    expectRail(panel, .music)
    #expect(panel.island.caption.placeholder && !panel.island.settings.status.sampling)
    panel.collapse()
    panel.expand()
    #expect(panel.island.surface == .music)
    expectRail(panel, .music)
    panel.refresh()
    #expect(panel.island.surface == .music && panel.island.caption.placeholder)
}

@MainActor @Test func reopeningRemembersLastVisitedPage() throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (panel, media) = try playingPanel(folder)
    defer {
        panel.collapse()
        panel.close()
    }
    // Paused music stays on music across collapse and reopen.
    media.accept(try JSONDecoder().decode(Track.self, from: Data(#"{"title":"Track","playing":false}"#.utf8)))
    panel.expand()
    #expect(panel.island.surface == .tasks(0))
    panel.island.pages.musicButton.performClick(nil)
    #expect(panel.island.surface == .music)
    panel.collapse()
    panel.expand()
    #expect(panel.island.surface == .music)
    expectRail(panel, .music)
    panel.refresh()
    #expect(panel.island.surface == .music)

    // Tasks stays on tasks across collapse and reopen even when music resumes.
    panel.island.pages.tasksButton.performClick(nil)
    #expect(panel.island.surface == .tasks(0))
    panel.collapse()
    media.accept(try JSONDecoder().decode(Track.self, from: Data(#"{"title":"Track","playing":true}"#.utf8)))
    panel.expand()
    #expect(panel.island.surface == .tasks(0))
    expectRail(panel, .tasks)

    // Settings stays on settings across collapse and reopen, defaulting to machine status.
    panel.island.pages.settingsButton.performClick(nil)
    #expect(panel.island.surface == .settings)
    let settings = panel.island.settings
    settings.generalTab.performClick(nil)
    #expect(settings.section == .general && !settings.status.sampling)
    panel.collapse()
    #expect(panel.island.surface == .pill)
    #expect(panel.island.pages.isHidden && !settings.monitoring && !settings.status.sampling)
    panel.expand()
    #expect(panel.island.surface == .settings)
    expectRail(panel, .settings)
    #expect(settings.section == .system && settings.status.sampling)
    // Clicking the gear again still returns to the page open before settings.
    panel.island.pages.settingsButton.performClick(nil)
    #expect(panel.island.surface == .tasks(0))
    expectRail(panel, .tasks)

    // Wheel navigation remembers the inbox even when empty.
    try scroll(panel, -30, at: 1)
    panel.collapse()
    panel.expand()
    expectRail(panel, .inbox)
    #expect(panel.island.surface == .inbox(0))
    try scroll(panel, -30, at: 2)
    #expect(panel.island.surface == .settings)
    panel.collapse()
    panel.expand()
    #expect(panel.island.surface == .settings && settings.section == .system && settings.status.sampling)

    // The status shortcut does not overwrite an explicit inbox visit.
    panel.island.pages.tasksButton.performClick(nil)
    #expect(panel.island.surface == .tasks(0))
    panel.setUnread([Alert(id: "u1", source: "feishu", priority: .quiet, title: "未读消息")])
    panel.island.pages.inboxButton.performClick(nil)
    #expect(panel.island.surface == .inbox(1))
    panel.collapse()
    panel.expand()
    #expect(panel.island.surface == .inbox(1))
    panel.collapse()
    panel.expand(status: true)
    #expect(panel.island.surface == .settings && settings.section == .system && settings.status.sampling)
    panel.island.pages.settingsButton.performClick(nil)
    #expect(panel.island.surface == .inbox(1))
    panel.collapse()
    panel.expand(status: true)
    #expect(panel.island.surface == .settings)
    panel.collapse()
    panel.expand()
    #expect(panel.island.surface == .inbox(1))
}

@MainActor @Test func motionTimingsStayCrisp() {
    #expect((0.24...0.28).contains(Island.pageDuration))
    #expect((0.24...0.28).contains(PageSwitch.switchDuration))
    #expect((0.28...0.32).contains(Panel.morphDuration))
    var wheel = WheelGesture()
    func roll(_ time: Double) -> WheelGesture.Result {
        wheel.route(dx: 0, dy: -1, precise: false, atTop: true, atBottom: true, momentum: false,
            began: true, time: time, page: .music)
    }
    #expect(roll(1) == .switchPage(.tasks))
    #expect(roll(1.2) == .consume)
    #expect(roll(1.25) == .switchPage(.tasks))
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
    // Other AppKit tests can occupy the main actor past both timer deadlines.
    let deadline = ContinuousClock.now + .seconds(1)
    while finished.isEmpty && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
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

@MainActor @Test func unreadOpensOnceAndEndsOnEmptyInbox() throws {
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
    #expect(panel.island.surface == .pill)
    panel.expand()
    let rail = panel.island.pages
    #expect(!rail.unreadDot.isHidden && rail.inboxButton.frame.contains(rail.unreadDot.frame))
    rail.inboxButton.performClick(nil)
    #expect(panel.island.surface == .inbox(2))
    expectRail(panel, .inbox)
    #expect(!panel.island.inbox.isHidden && panel.island.inbox.rows.items.count == 2)
    let first = try #require(panel.island.inbox.rows.items.first)
    panel.island.inbox.rows.clicked(first)
    #expect(panel.island.surface == .inbox(1))
    #expect(panel.island.unread.count == 1 && inbox.unread.count == 1)
    let last = try #require(panel.island.inbox.rows.items.first)
    #expect(last.id != first.id)
    panel.island.inbox.rows.clicked(last)
    #expect(Set(opened) == ["q1", "q2"] && inbox.unread.isEmpty)
    #expect(panel.island.surface == .inbox(0))
    #expect(panel.island.inbox.isHidden && rail.unreadDot.isHidden)
    expectRail(panel, .inbox)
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

@MainActor @Test func clearUnreadPersistsWithoutOpeningOrDroppingNewAlerts() throws {
    let folder = scratch()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent(AlertFile.name)
    let (panel, _) = try playingPanel(folder)
    defer {
        panel.collapse()
        panel.close()
    }
    var inbox = AlertInbox()
    let alerts = try #require(AlertFile.decode(Data("""
        [{"id":"a","title":"A"},{"id":"b","title":"B"},{"id":"i","title":"I","priority":"interrupt"}]
        """.utf8)))
    inbox.sync(alerts)
    inbox.post(Alert(id: "memory", source: "atoll", priority: .quiet, title: "Memory"))
    inbox.post(Alert(id: "urgent", source: "local", priority: .interrupt, title: "Urgent"))
    panel.unreadOpened = { _ in Issue.record("Clear must not open individual alerts") }
    panel.island.clearUnread = { [weak panel] in
        do {
            try inbox.clearUnread(at: file)
            panel?.setUnread(inbox.unread)
        } catch { Issue.record(error) }
    }
    panel.setUnread(inbox.unread)
    panel.showInbox()
    let button = panel.island.clearButton
    #expect(!button.isHidden && panel.island.surface == .inbox(3))
    #expect(button.frame.maxY < panel.island.inbox.frame.minY)
    // A producer appended a new entry before the watcher could deliver it.
    try Data("""
        [{"id":"a","title":"A"},{"id":"b","title":"B"},{"id":"i","title":"I","priority":"interrupt"},
         {"id":"new","title":"New"}]
        """.utf8).write(to: file)
    // Dispatch the real target/action without blocking other main-actor tests for a click animation.
    #expect(button.sendAction(button.action, to: button.target))
    #expect(button.isHidden && panel.island.surface == .inbox(0) && inbox.unread.isEmpty)
    #expect(inbox.pending.map(\.id) == ["i", "urgent"])
    inbox.sync(alerts)
    #expect(inbox.unread.isEmpty)
    var restarted = AlertInbox()
    restarted.sync(try #require(AlertFile.decode(Data(contentsOf: file))))
    #expect(restarted.unread.map(\.id) == ["new"] && restarted.pending.map(\.id) == ["i"])
    expectRail(panel, .inbox)
    #expect(panel.island.pages.unreadDot.isHidden)
}

@Test func clearUnreadPreservesPriorityUpgrade() throws {
    let folder = scratch()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent(AlertFile.name)
    var inbox = AlertInbox()
    inbox.sync([Alert(id: "cpu", source: "z3", priority: .quiet, title: "CPU")])
    try Data(#"[{"id":"cpu","title":"Sustained","priority":"INTERRUPT"}]"#.utf8).write(to: file)
    try inbox.clearUnread(at: file)
    let promoted = try #require(AlertFile.decode(Data(contentsOf: file)))
    inbox.sync(promoted)
    #expect(inbox.pending.map(\.id) == ["cpu"] && inbox.unread.isEmpty)
    let taken = inbox.takeInterrupt()
    #expect(taken?.id == "cpu")
    inbox.sync(promoted)
    #expect(inbox.pending.isEmpty)
}

@Test func clearUnreadRespectsProducerLock() throws {
    let folder = scratch()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent(AlertFile.name)
    let original = Data(#"[{"id":"a","title":"A"}]"#.utf8)
    try original.write(to: file)
    let producer = open(folder.appendingPathComponent(".alerts.lock").path, O_CREAT | O_RDWR, 0o600)
    try #require(producer >= 0)
    defer { close(producer) }
    try #require(flock(producer, LOCK_EX | LOCK_NB) == 0)
    var inbox = AlertInbox()
    inbox.sync(try #require(AlertFile.decode(original)))
    #expect(throws: POSIXError.self) { try inbox.clearUnread(at: file) }
    #expect(inbox.unread.map(\.id) == ["a"])
    #expect(try Data(contentsOf: file) == original)
    try #require(flock(producer, LOCK_UN) == 0)
    try inbox.clearUnread(at: file)
    try inbox.clearUnread(at: file)
    #expect(inbox.unread.isEmpty)
    #expect(AlertFile.decode(try Data(contentsOf: file)) == [])
}

private func quiet(_ id: String) -> Alert {
    Alert(id: id, source: "z3", priority: .quiet, title: id, summary: "Details")
}

@Test func exposureRequiresContinuousDwellAndResetsBetweenVisits() {
    let t = SuspendingClock.now
    let a = quiet("a"), b = quiet("b"), c = quiet("c")
    var session = UnreadExposure()
    session.update(visible: [a, b], at: t)
    session.update(visible: [b, c], at: t + .milliseconds(799))
    session.update(visible: [a, c], at: t + .milliseconds(800))
    #expect(session.finish(at: t + .milliseconds(1598)) == [b])
    #expect(session.finish(at: t + .seconds(4)).isEmpty)
    session.update(visible: [a], at: t + .seconds(5))
    #expect(session.finish(at: t + .milliseconds(5799)).isEmpty)
    session.update(visible: [a], at: t + .seconds(6))
    #expect(session.finish(at: t + .milliseconds(6800)) == [a])
}

@Test func replacedAndRetractedAlertsCannotInheritExposure() {
    let t = SuspendingClock.now
    var session = UnreadExposure()
    let old = quiet("old"), other = quiet("other")
    let replacement = Alert(id: old.id, source: old.source, priority: .quiet, title: "New")
    session.update(visible: [old, other], at: t)
    session.update(visible: [], at: t + .seconds(1))
    session.retain([replacement])
    session.update(visible: [replacement, other], at: t + .seconds(2))
    #expect(session.finish(at: t + .milliseconds(2799)).isEmpty)
}

@MainActor @Test func viewportTracksTextThroughScrollingRefreshAndExit() throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (panel, _) = try playingPanel(folder)
    defer { panel.close() }
    var time = SuspendingClock.now
    panel.exposureTime = { time }
    panel.reduceMotion = { true }
    panel.windowVisible = { _ in true }
    var items = (1...7).map { quiet(String($0)) }
    var commits: [Set<Alert>] = []
    panel.commitSeen = { seen in
        commits.append(seen)
        items.removeAll(where: seen.contains)
        return items
    }
    panel.setUnread(items)
    time += .seconds(4)
    panel.expand()
    time += .seconds(4)
    panel.showInbox()
    let scroll = panel.island.inbox
    let clip = scroll.contentView
    #expect(scroll.rows.visibleAlerts(in: scroll.rows.visibleRect) == Set(items.prefix(3)))
    time += .milliseconds(500)
    clip.scroll(to: CGPoint(x: 0, y: 2 * AlertRows.height))
    scroll.reflectScrolledClipView(clip)
    time += .milliseconds(600)
    panel.refresh()
    time += .milliseconds(300)
    items.insert(quiet("new"), at: 2)
    panel.setUnread(items)
    #expect(commits.isEmpty && panel.island.inbox.rows.items == items)
    time += .milliseconds(400)
    panel.showSettings()
    #expect(commits == [[quiet("3"), quiet("4"), quiet("5")]])
    #expect(panel.island.unread.map(\.id) == ["1", "2", "new", "6", "7"])
    time += .seconds(3)
    panel.showInbox()
    time += .milliseconds(799)
    panel.collapse()
    #expect(commits.count == 1)
    panel.showInbox()
    time += .seconds(2)
    panel.collapse()
    #expect(commits.last == [quiet("1"), quiet("2"), quiet("new")])
    #expect(panel.island.surface == .pill)
    panel.showInbox()
    time += .seconds(2)
    panel.collapse()
    #expect(panel.island.unread.isEmpty && panel.island.surface == .pill)
}

@MainActor @Test func hiddenWindowAndImmediateActionsDoNotDoubleCommit() throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (panel, _) = try playingPanel(folder)
    var time = SuspendingClock.now
    panel.exposureTime = { time }
    panel.reduceMotion = { true }
    var commits: [Set<Alert>] = []
    panel.commitSeen = { commits.append($0); return [] }
    panel.setUnread([quiet("one"), quiet("two")])
    panel.showInbox()
    time += .seconds(5)
    panel.select(music: false)
    #expect(commits.isEmpty)
    panel.windowVisible = { _ in true }
    panel.showInbox()
    time += .seconds(2)
    var opened: [Alert] = []
    panel.unreadOpened = { opened.append($0) }
    panel.island.inbox.rows.clicked(quiet("one"))
    #expect(opened == [quiet("one")] && commits.isEmpty)
    panel.close()
    #expect(commits == [[quiet("two")]])
}

@MainActor @Test func clearButtonDiscardsAlreadySeenBatch() throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (panel, _) = try playingPanel(folder)
    defer { panel.close() }
    var time = SuspendingClock.now
    panel.exposureTime = { time }
    panel.reduceMotion = { true }
    panel.windowVisible = { _ in true }
    panel.commitSeen = { _ in Issue.record("Duplicate commit"); return nil }
    panel.island.clearUnread = { [weak panel] in panel?.setUnread([]) }
    panel.setUnread([quiet("one")])
    panel.showInbox()
    time += .seconds(2)
    panel.refresh()
    let button = panel.island.clearButton
    #expect(button.sendAction(button.action, to: button.target))
    #expect(panel.island.unread.isEmpty && panel.island.surface == .inbox(0))
    panel.collapse()
}

@Test func seenBatchPersistsMixedSourcesAndPreservesProducerChanges() throws {
    let folder = scratch()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent(AlertFile.name)
    var inbox = AlertInbox()
    let original = try #require(AlertFile.decode(Data("""
        [{"id":"cpu","title":"CPU"},{"id":"keep","title":"K"},{"id":"changed","title":"A"},
         {"id":"promote","title":"P"}]
        """.utf8)))
    inbox.sync(original)
    let memory = Alert(id: "memory", source: MemoryAlert.source, priority: .quiet, title: "Memory")
    inbox.post(memory)
    inbox.post(Alert(id: "urgent", source: "other", priority: .interrupt, title: "Urgent"))
    let seen = Set(inbox.unread.filter { $0.id != "keep" })
    let before = inbox.unread
    try Data("broken".utf8).write(to: file)
    #expect(throws: (any Error).self) { try inbox.clearUnread(seen, at: file) }
    #expect(inbox.unread == before)
    try Data("""
        [{"id":"cpu","title":"CPU"},{"id":"keep","title":"K"},{"id":"changed","title":"B"},
         {"id":"promote","title":"P","priority":"interrupt"},{"id":"fresh","title":"N"}]
        """.utf8).write(to: file)
    try inbox.clearUnread(seen, at: file)
    #expect(Set(inbox.unread.map(\.id)) == ["keep", "changed"])
    inbox.sync(original)
    #expect(Set(inbox.unread.map(\.id)) == ["keep", "changed"])
    let disk = try #require(AlertFile.decode(Data(contentsOf: file)))
    #expect(disk.map(\.id) == ["keep", "changed", "promote", "fresh"])
    inbox.sync(disk)
    #expect(inbox.pending.map(\.id) == ["urgent", "promote"])
    #expect(inbox.unread.map(\.id) == ["fresh", "changed", "keep"])
    var restarted = AlertInbox()
    restarted.sync(disk)
    #expect(restarted.unread == inbox.unread)
    #expect(restarted.pending.map(\.id) == ["promote"])
    let promoted = Alert(id: "cpu", source: "z3", priority: .interrupt, title: "CPU")
    inbox.sync([promoted])
    #expect(inbox.pending.contains(promoted))
}

@MainActor @Test func returningToInboxRestoresScrollRouting() throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (panel, _) = try playingPanel(folder)
    defer { panel.close() }
    panel.setUnread((1...5).map { quiet(String($0)) })
    panel.showInbox()
    panel.showSettings()
    panel.showSettings()
    #expect(panel.island.surface == .inbox(5))
    expectRail(panel, .inbox)
    #expect(try panel.wheelAction(wheelEvent(-30, at: 1)) == .pass)
}

@Test func duplicateQuietIDsFollowFirstDecodedRowWhenClearing() throws {
    let folder = scratch()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent(AlertFile.name)
    let data = Data(#"[{"id":"a","title":"A"},{"id":"a","title":"duplicate"}]"#.utf8)
    for manual in [false, true] {
        try data.write(to: file)
        var inbox = AlertInbox()
        inbox.sync(try #require(AlertFile.decode(data)))
        #expect(inbox.unread.map(\.title) == ["A"])
        if manual { try inbox.clearUnread(at: file) }
        else { try inbox.clearUnread(Set(inbox.unread), at: file) }
        #expect(inbox.unread.isEmpty)
        #expect(AlertFile.decode(try Data(contentsOf: file)) == [])
    }
}

@MainActor @Test func suspendedOrOccludedIntervalsNeverAccumulateDwell() throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (panel, _) = try playingPanel(folder)
    defer { panel.close() }
    var time = SuspendingClock.now
    var visible = true
    panel.exposureTime = { time }
    panel.windowVisible = { _ in visible }
    panel.reduceMotion = { false }
    var commits: [Set<Alert>] = []
    panel.commitSeen = { commits.append($0); return [] }
    panel.setUnread([quiet("first")])
    panel.showInbox()
    time += .seconds(Panel.morphDuration) + .milliseconds(799)
    panel.collapse()
    #expect(commits.isEmpty)
    panel.showInbox()
    time += .seconds(Panel.morphDuration) + .milliseconds(799)
    visible = false
    NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: panel)
    time += .seconds(3)
    visible = true
    NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: panel)
    time += .milliseconds(799)
    panel.workspaceChanged(Notification(name: NSWorkspace.screensDidSleepNotification))
    panel.setUnread([quiet("new"), quiet("first")])
    time += .seconds(10)
    panel.workspaceChanged(Notification(name: NSWorkspace.sessionDidResignActiveNotification))
    panel.workspaceChanged(Notification(name: NSWorkspace.screensDidWakeNotification))
    time += .seconds(2)
    panel.workspaceChanged(Notification(name: NSWorkspace.sessionDidBecomeActiveNotification))
    time += .milliseconds(799)
    panel.collapse()
    #expect(commits.isEmpty)
    panel.showInbox()
    time += .seconds(Panel.morphDuration) + .milliseconds(800)
    panel.collapse()
    #expect(commits == [[quiet("first"), quiet("new")]])
}

@MainActor @Test func failedCleanupKeepsBothInboxesAndTerminationRetriesAfterViewing() throws {
    let folder = scratch()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent(AlertFile.name)
    let (first, _) = try playingPanel(folder)
    let (other, _) = try playingPanel(folder)
    defer { first.close(); other.close() }
    let app = AppDelegate(preferences: Preferences(folder: folder), alertFile: file, panels: [first, other])
    let data = Data(#"[{"id":"a","title":"A"}]"#.utf8)
    let items = try #require(AlertFile.decode(data))
    app.receive(items)
    var time = SuspendingClock.now
    first.windowVisible = { _ in true }
    first.exposureTime = { time }
    first.showInbox()
    time += .seconds(2)
    try Data("broken".utf8).write(to: file)
    first.collapse()
    #expect(first.island.surface == .pill)
    #expect(first.island.unread == items && other.island.unread == items)
    try data.write(to: file)
    first.showInbox()
    time += .seconds(2)
    app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    #expect(first.island.unread.isEmpty && other.island.unread.isEmpty)
    #expect(other.island.surface == .pill)
    #expect(AlertFile.decode(try Data(contentsOf: file)) == [])
    app.receive(items)
    #expect(first.island.unread.isEmpty && other.island.unread.isEmpty)
}

@MainActor @Test func quietAlertsLeaveCollapsedGeometryAndPlaybackAlone() throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (playing, _) = try playingPanel(folder)
    let idle = Panel(screen: try #require(NSScreen.screens.first), media: Media(), preferences: Preferences(folder: folder))
    defer { playing.close(); idle.close() }
    for (panel, surface) in [(playing, Surface.pill), (idle, .idle)] {
        let frame = panel.frame
        let view = panel.island
        func rightEdge() throws -> Data {
            let rect = CGRect(x: view.bounds.maxX - 44, y: 0, width: 44, height: view.bounds.height)
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: rect))
            view.cacheDisplay(in: rect, to: bitmap)
            return try #require(bitmap.representation(using: .png, properties: [:]))
        }
        let original = try rightEdge()
        panel.setUnread((1...100).map { quiet(String($0)) })
        #expect(try rightEdge() == original)
        #expect(panel.island.surface == surface && panel.frame == frame)
        #expect(panel.island.wave.isHidden == (surface == .idle))
        panel.expand()
        #expect(!panel.island.pages.unreadDot.isHidden)
        panel.collapse()
        #expect(panel.island.surface == surface && panel.island.pages.isHidden)
    }
}

@MainActor @Test func inboxWheelCommitsOnlyAfterContinuousDwell() throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (panel, _) = try playingPanel(folder)
    defer { panel.close() }
    var time = SuspendingClock.now
    panel.exposureTime = { time }
    panel.windowVisible = { _ in true }
    panel.reduceMotion = { false }
    var commits: [Set<Alert>] = []
    panel.commitSeen = { commits.append($0); return [] }
    panel.expand()
    panel.island.pages.tasksButton.performClick(nil)
    panel.setUnread([quiet("one")])
    try scroll(panel, -30, at: 1)
    expectRail(panel, .inbox)
    time += .seconds(Island.pageDuration) + .milliseconds(799)
    try scroll(panel, 30, at: 2)
    expectRail(panel, .tasks)
    #expect(commits.isEmpty && !panel.island.pages.unreadDot.isHidden)
    try scroll(panel, -30, at: 3)
    time += .seconds(Island.pageDuration) + .milliseconds(800)
    try scroll(panel, -30, at: 4)
    expectRail(panel, .settings)
    #expect(commits == [[quiet("one")]] && panel.island.pages.unreadDot.isHidden)
    panel.island.pages.settingsButton.performClick(nil)
    expectRail(panel, .inbox)
    #expect(panel.island.surface == .inbox(0) && panel.island.clearButton.isHidden)
    panel.setUnread([quiet("new")])
    #expect(panel.island.surface == .inbox(1) && !panel.island.pages.unreadDot.isHidden)
    #expect(!panel.island.inbox.isHidden && !panel.island.clearButton.isHidden)
}

@MainActor @Test func longInboxNeedsFreshGesturesAtBothEdges() throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (panel, _) = try playingPanel(folder)
    defer { panel.close() }
    panel.setUnread((1...8).map { quiet(String($0)) })
    panel.showInbox()
    let list = panel.island.inbox
    #expect(panel.island.scrollingList === list)
    #expect(try panel.wheelAction(wheelEvent(-30, at: 1)) == .pass)
    let clip = list.contentView
    clip.scroll(to: CGPoint(x: 0, y: list.rows.bounds.height - clip.bounds.height))
    list.reflectScrolledClipView(clip)
    #expect(try panel.wheelAction(wheelEvent(-30, at: 1.1)) == .pass)
    try scroll(panel, -30, at: 2)
    expectRail(panel, .settings)
    try scroll(panel, 30, at: 3)
    expectRail(panel, .inbox)
    #expect(clip.bounds.minY == 0)
    clip.scroll(to: CGPoint(x: 0, y: 30))
    list.reflectScrolledClipView(clip)
    #expect(try panel.wheelAction(wheelEvent(30, at: 4)) == .pass)
    clip.scroll(to: .zero)
    list.reflectScrolledClipView(clip)
    #expect(try panel.wheelAction(wheelEvent(30, at: 4.1)) == .pass)
    try scroll(panel, 30, at: 5)
    expectRail(panel, .tasks)
}
