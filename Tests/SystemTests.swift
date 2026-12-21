import AppKit
import Testing

@testable import Atoll
@testable import AtollCore

private let gib: UInt64 = 1 << 30
private let mib: UInt64 = 1 << 20

@Test func cpuUsageFromTickDeltas() throws {
    let a = CPUTicks(user: 100, system: 50, idle: 800, nice: 50)
    let b = CPUTicks(user: 160, system: 80, idle: 1_000, nice: 60)
    // busy 60 + 30 + 10 = 100 of 300 ticks
    let usage = try #require(CPUTicks.usage(from: a, to: b))
    #expect(abs(usage - 1.0 / 3.0) < 1e-9)
    #expect(CPUTicks.usage(from: a, to: a) == nil)
    let idle = CPUTicks(user: 100, system: 50, idle: 900, nice: 50)
    #expect(CPUTicks.usage(from: a, to: idle) == 0)
}

@Test func cpuUsageSurvivesCounterWrap() throws {
    let a = CPUTicks(user: .max - 9, system: 0, idle: .max - 19, nice: 0)
    let b = CPUTicks(user: 10, system: 0, idle: 20, nice: 0)
    // 20 busy ticks and 40 idle ticks across the wrap.
    let usage = try #require(CPUTicks.usage(from: a, to: b))
    #expect(abs(usage - 20.0 / 60.0) < 1e-9)
}

@Test func byteFormatting() {
    #expect(SystemFormat.bytes(0) == "0 MB")
    #expect(SystemFormat.bytes(512) == "< 1 MB")
    #expect(SystemFormat.bytes(820 * mib) == "820 MB")
    #expect(SystemFormat.bytes(16 * gib) == "16 GB")
    #expect(SystemFormat.bytes(gib * 112 / 10) == "11.2 GB")
    #expect(SystemFormat.bytes(gib * 3 + gib / 20) == "3 GB")
    #expect(SystemFormat.bytes(250 * gib) == "250 GB")
    #expect(SystemFormat.bytes(1_536 * gib) == "1.5 TB")
    #expect(SystemFormat.bytes(120_000_000_000, decimal: true) == "120 GB")
    #expect(SystemFormat.bytes(494_380_000_000, decimal: true) == "494 GB")
    #expect(SystemFormat.pair(gib * 112 / 10, 16 * gib) == "11.2 / 16 GB")
    #expect(SystemFormat.pair(820 * mib, 2 * gib) == "820 MB / 2 GB")
    #expect(SystemFormat.swap(used: 0, total: 0) == "未使用")
    #expect(SystemFormat.swap(used: 1_228 * mib, total: 2 * gib) == "1.2 / 2 GB")
}

@Test func percentAndUptimeFormatting() {
    #expect(SystemFormat.percent(nil) == "—")
    #expect(SystemFormat.percent(.nan) == "—")
    #expect(SystemFormat.percent(0.234) == "23%")
    #expect(SystemFormat.percent(0.995) == "100%")
    #expect(SystemFormat.percent(1.4) == "100%")
    #expect(SystemFormat.percent(-0.1) == "0%")
    #expect(SystemFormat.uptime(42) == "不到 1 分钟")
    #expect(SystemFormat.uptime(12 * 60 + 5) == "12 分钟")
    #expect(SystemFormat.uptime(5 * 3600) == "5 小时")
    #expect(SystemFormat.uptime(5 * 3600 + 12 * 60) == "5 小时 12 分")
    #expect(SystemFormat.uptime(3 * 86400 + 4 * 3600 + 59) == "3 天 4 小时")
    #expect(SystemFormat.uptime(2 * 86400) == "2 天")
    #expect(SystemFormat.uptime(-1) == "—")
}

@Test func pressureAndStrainLevels() {
    #expect(MemoryPressure(kernelLevel: 1) == .normal)
    #expect(MemoryPressure(kernelLevel: 2) == .warning)
    #expect(MemoryPressure(kernelLevel: 4) == .critical)
    #expect(MemoryPressure(kernelLevel: 0) == nil)
    // The free percentage decides; 25% is the boundary for "tight".
    #expect(MemoryStrain(pressure: .warning, freePercent: 36) == .calm)
    #expect(MemoryStrain(pressure: .normal, freePercent: 25) == .calm)
    #expect(MemoryStrain(pressure: .normal, freePercent: 24) == .tight)
    #expect(MemoryStrain(pressure: .normal, freePercent: 10) == .tight)
    #expect(MemoryStrain(pressure: .normal, freePercent: 9) == .critical)
    #expect(MemoryStrain(pressure: .critical, freePercent: 60) == .critical)
    #expect(MemoryStrain(pressure: .warning, freePercent: nil) == .tight)
    #expect(MemoryStrain(pressure: .normal, freePercent: nil) == .calm)
    #expect(ThermalLevel(.serious).text == "过热")
}

@Test func batteryDescriptions() throws {
    let charging = try #require(
        Battery(description: [
            "Type": "InternalBattery", "Current Capacity": 86, "Max Capacity": 100, "Is Charging": true,
            "Power Source State": "AC Power",
        ]))
    #expect(charging.text == "86% · 充电中")
    let full = try #require(
        Battery(description: [
            "Type": "InternalBattery", "Current Capacity": 100, "Max Capacity": 100, "Is Charged": true,
            "Power Source State": "AC Power",
        ]))
    #expect(full.text == "100% · 已充满")
    let held = Battery(level: 80, charging: false, external: true, charged: false)
    #expect(held.text == "80% · 已接电源")
    let unplugged = try #require(
        Battery(description: [
            "Type": "InternalBattery", "Current Capacity": 3200, "Max Capacity": 5000,
            "Power Source State": "Battery Power",
        ]))
    #expect(unplugged.text == "64% · 电池供电")
    #expect(Battery(description: ["Type": "UPS", "Current Capacity": 50]) == nil)
    #expect(Battery(description: ["Type": "InternalBattery", "Is Present": false, "Current Capacity": 50]) == nil)
}

@Test func processGroupingByApp() {
    #expect(
        ProcessUsage.group(
            path:
                "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
        ) == "Google Chrome")
    #expect(ProcessUsage.group(path: "/Applications/Android Studio.app/Contents/MacOS/studio") == "Android Studio")
    #expect(ProcessUsage.group(path: "/opt/homebrew/bin/node") == "node")
    #expect(ProcessUsage.group(path: "") == nil)
    let rows = [
        ProcessUsage(name: "Google Chrome", bytes: 400 * mib), ProcessUsage(name: "Android Studio", bytes: 3 * gib),
        ProcessUsage(name: "Google Chrome", bytes: 900 * mib), ProcessUsage(name: "node", bytes: 200 * mib),
        ProcessUsage(name: "Atoll", bytes: 30 * mib), ProcessUsage(name: "", bytes: 9 * gib),
    ]
    let top = ProcessUsage.top(rows, limit: 3)
    #expect(top.map(\.name) == ["Android Studio", "Google Chrome", "node"])
    #expect(top[1].bytes == 1_300 * mib)
    #expect(SystemFormat.top(top) == "Android Studio ≈3 GB  ·  Google Chrome ≈1.3 GB  ·  node ≈200 MB")
    #expect(SystemFormat.top([]) == "—")
}

@Test func memoryAlertPolicyIsCalmAndThrottled() {
    var policy = MemoryAlertPolicy()
    let start = Date(timeIntervalSince1970: 1_000_000)
    // Kernel warnings with plenty of free memory stay silent.
    #expect(policy.decide(.warning, freePercent: 36, now: start) == .none)
    #expect(policy.decide(.warning, freePercent: 18, now: start) == .quiet)
    #expect(policy.decide(.warning, freePercent: 15, now: start.addingTimeInterval(60)) == .none)
    #expect(policy.decide(.normal, freePercent: 40, now: start.addingTimeInterval(120)) == .retract)
    // Flapping back within the cooldown does not raise it again.
    #expect(policy.decide(.warning, freePercent: 20, now: start.addingTimeInterval(180)) == .none)
    // Escalation still interrupts once.
    #expect(policy.decide(.critical, freePercent: 20, now: start.addingTimeInterval(200)) == .interrupt)
    #expect(policy.decide(.critical, freePercent: 5, now: start.addingTimeInterval(260)) == .none)
    let later = start.addingTimeInterval(200 + MemoryAlertPolicy.cooldown)
    #expect(policy.decide(.critical, freePercent: 5, now: later) == .interrupt)
    #expect(policy.decide(.warning, freePercent: 20, now: later.addingTimeInterval(MemoryAlertPolicy.cooldown)) == .quiet)
}

@Test func memoryAlertText() throws {
    let now = Date(timeIntervalSince1970: 2_000_000)
    let quiet = try #require(
        MemoryAlert.make(
            .quiet, freePercent: 18, top: ProcessUsage(name: "Android Studio", bytes: 6 * gib), now: now))
    #expect(quiet.priority == .quiet && quiet.source == MemoryAlert.source)
    #expect(quiet.title == "内存吃紧")
    #expect(quiet.summary == "空闲 18% · 最占内存 Android Studio ≈6 GB")
    #expect(quiet.url == nil && quiet.createdAt == now)
    let loud = try #require(MemoryAlert.make(.interrupt, freePercent: nil, top: nil, now: now))
    #expect(loud.priority == .interrupt && loud.title == "内存告急" && loud.summary.isEmpty)
    #expect(MemoryAlert.make(.retract, freePercent: 5, top: nil) == nil)
}

@Test func localAlertsSurviveFileReloads() throws {
    var inbox = AlertInbox()
    let filed = Alert(
        id: "f1", source: "feishu", priority: .quiet, title: "周会纪要", createdAt: Date(timeIntervalSince1970: 10))
    inbox.sync([filed])
    let first = try #require(
        MemoryAlert.make(.quiet, freePercent: 20, top: nil, now: Date(timeIntervalSince1970: 20)))
    inbox.post(first)
    #expect(inbox.unread.map(\.id) == [first.id, "f1"])
    // A file reload keeps the in-app alert.
    inbox.sync([filed])
    #expect(inbox.unread.map(\.id) == [first.id, "f1"])
    // A newer alert of the same source replaces the older one.
    let second = try #require(
        MemoryAlert.make(.quiet, freePercent: 15, top: nil, now: Date(timeIntervalSince1970: 30)))
    inbox.post(second)
    #expect(inbox.unread.map(\.id) == [second.id, "f1"])
    let withdrawn = inbox.retract(source: MemoryAlert.source)
    let again = inbox.retract(source: MemoryAlert.source)
    #expect(withdrawn && !again)
    #expect(inbox.unread.map(\.id) == ["f1"])
    // Reading an in-app alert removes it for good.
    inbox.post(first)
    let read = inbox.read(first.id)
    #expect(read != nil)
    inbox.sync([filed])
    #expect(inbox.unread.map(\.id) == ["f1"])
    // Interrupts queue once, survive a reload and are consumed when taken.
    let loud = try #require(MemoryAlert.make(.interrupt, freePercent: 5, top: nil))
    inbox.post(loud)
    inbox.sync([])
    #expect(inbox.pending.map(\.id) == [loud.id])
    let taken = inbox.takeInterrupt()
    #expect(taken?.id == loud.id)
    inbox.sync([])
    #expect(inbox.pending.isEmpty && inbox.unread.isEmpty)
}

@Test func liveProbeReadsThisMachine() async throws {
    let sampler = SystemSampler()
    let first = await sampler.sample(processes: 0)
    #expect(first.cpu == nil)
    #expect(first.memoryTotal > 0 && first.memoryUsed > 0 && first.memoryUsed <= first.memoryTotal)
    let free = try #require(first.freePercent)
    #expect((0...100).contains(free))
    #expect(first.uptime > 60)
    #expect((first.diskFree ?? 0) > 0 && (first.diskTotal ?? 0) >= (first.diskFree ?? 0))
    try await Task.sleep(for: .seconds(SystemStatus.firstDelay))
    let clock = ContinuousClock()
    var second = SystemSnapshot()
    let elapsed = await clock.measure { second = await sampler.sample() }
    var retries = 0
    while second.cpu == nil && retries < 5 {
        try await Task.sleep(for: .milliseconds(400))
        second = await sampler.sample()
        retries += 1
    }
    let cpu = try #require(second.cpu)
    #expect((0...1).contains(cpu))
    #expect(!second.top.isEmpty && second.top.count <= 3)
    // One full sample, process scan included, must stay cheap.
    #expect(elapsed < .milliseconds(250))
    print("System sample took \(elapsed), top \(SystemFormat.top(second.top))")
}

@MainActor @Test func worstCaseValuesFitTheirSlots() {
    let font = SystemStatus.valueFont
    func width(_ text: String) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) }
    let heavy = SystemSnapshot(
        cpu: 1, memoryUsed: 999 * mib, memoryTotal: 128 * gib, freePercent: 100, pressure: .critical,
        swapUsed: 999 * mib, swapTotal: 20 * gib, diskFree: 999_000_000_000, diskTotal: 4_000_000_000_000,
        battery: Battery(level: 100, charging: false, external: true, charged: false), thermal: .critical,
        uptime: 999 * 86400 + 23 * 3600)
    let text = SystemStatus.Values(heavy)
    #expect(width(text.cpu) <= SystemStatus.barValueWidth)
    #expect(width(text.memory) <= SystemStatus.barValueWidth)
    for value in [text.swap, text.disk, text.battery, text.thermal, text.uptime] {
        #expect(width(value) <= SystemStatus.columnWidth - 64 - 4, "\(value) overflows")
    }
    // The free figure shares its row with the pressure word on the left.
    #expect(width(text.free) <= SystemStatus.columnWidth - 116 - 8)
    #expect(SystemStatus.Values(nil).cpu == "—" && SystemStatus.Values(nil).top == "—")
    // Rows stay inside the island and above its rounded bottom edge.
    #expect(SystemStatus.footerCenter + 10 <= 172 - 12)
    #expect(SystemStatus.columns[1] + SystemStatus.columnWidth <= 490)
}

@MainActor @Test func statusSamplesOnlyWhileVisible() async throws {
    _ = NSApplication.shared
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let prefs = Preferences(folder: folder)
    let media = Media(favorites: Favorites(trusted: { false }))
    media.accept(try JSONDecoder().decode(Track.self, from: Data(#"{"title":"Track","playing":true}"#.utf8)))
    let panel = Panel(screen: try #require(NSScreen.screens.first), media: media, preferences: prefs)
    prefs.changed = { [weak panel] in panel?.refresh() }
    defer {
        panel.collapse()
        panel.close()
    }
    panel.island.accessStatus = { false }
    panel.expand()
    let frame = panel.frame
    panel.island.pages.settingsButton.performClick(nil)
    let settings = panel.island.settings
    #expect(settings.systemTab.frame.maxX < settings.generalTab.frame.minX)
    #expect(settings.systemTab.attributedTitle.string == "本机")
    #expect(settings.generalTab.attributedTitle.string == "通用")
    #expect(SystemStatus.interval == 2)
    let status = settings.status
    #expect(settings.section == .system)
    #expect(status.sampling && !status.isHidden)
    #expect(!settings.monitoring)
    #expect(settings.playback.isHidden && settings.pause.isHidden && settings.permission.isHidden)
    #expect(panel.island.surface == .settings && panel.frame == frame)
    let limit = ContinuousClock.now.advanced(by: .seconds(3))
    while status.snapshot == nil && ContinuousClock.now < limit { try await Task.sleep(for: .milliseconds(20)) }
    #expect((status.snapshot?.memoryTotal ?? 0) > 0)
    // Media updates re-render settings without restarting or duplicating the sampler.
    panel.refresh()
    #expect(status.sampling)
    // Wait past the initial CPU baseline refresh for a regular two-second tick.
    let first = try #require(status.snapshot).uptime
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    while (status.snapshot?.uptime ?? 0) < first + 1.5 && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(50))
    }
    #expect((status.snapshot?.uptime ?? 0) >= first + 1.5)
    // Leaving the page stops sampling at once.
    panel.select(music: false)
    #expect(!status.sampling && !settings.monitoring)
    panel.showSettings()
    #expect(settings.section == .system && status.sampling)
    panel.collapse()
    #expect(!status.sampling && !settings.monitoring)
    // Reopening returns to settings on machine status and restarts sampling.
    panel.expand()
    #expect(panel.island.surface == .settings && settings.section == .system && status.sampling)
    settings.generalTab.performClick(nil)
    #expect(!status.sampling && status.isHidden && settings.monitoring)
    #expect(!settings.playback.isHidden && !settings.permission.isHidden)
    panel.refresh()
    #expect(settings.section == .general && !status.sampling)
    panel.collapse()
    #expect(!settings.monitoring && !status.sampling)
    panel.expand()
    #expect(panel.island.surface == .settings && settings.section == .system && status.sampling && !settings.monitoring)
    settings.generalTab.performClick(nil)
    panel.showSettings()
    #expect(!settings.monitoring && !status.sampling)
    panel.showSettings()
    #expect(settings.section == .system && status.sampling && !settings.monitoring)
    settings.generalTab.performClick(nil)
    settings.systemTab.performClick(nil)
    #expect(status.sampling && !settings.monitoring)
    // The alert switch persists with the other preferences.
    #expect(prefs.memoryAlerts)
    status.alerts.state = .off
    _ = status.alerts.sendAction(status.alerts.action, to: status.alerts.target)
    #expect(!Preferences(folder: folder).memoryAlerts && status.alerts.state == .off)
    #expect(Preferences(folder: folder).showPlayback)
}

@MainActor @Test func memoryAlertOpensStatusPage() throws {
    _ = NSApplication.shared
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let media = Media(favorites: Favorites(trusted: { false }))
    let panel = Panel(
        screen: try #require(NSScreen.screens.first), media: media, preferences: Preferences(folder: folder))
    defer {
        panel.collapse()
        panel.close()
    }
    var inbox = AlertInbox()
    let alert = try #require(MemoryAlert.make(.quiet, freePercent: 18, top: nil))
    inbox.post(alert)
    panel.unreadOpened = { inbox.read($0.id) }
    panel.setUnread(inbox.unread)
    panel.showInbox()
    #expect(panel.island.surface == .inbox(1))
    panel.island.inbox.rows.clicked(alert)
    #expect(panel.island.surface == .settings)
    #expect(panel.island.settings.section == .system && panel.island.settings.status.sampling)
    #expect(inbox.unread.isEmpty)
    panel.collapse()
    #expect(!panel.island.settings.status.sampling)
    // Tapping an interrupt capsule about memory expands straight onto the status page.
    let loud = try #require(MemoryAlert.make(.interrupt, freePercent: 5, top: nil))
    #expect(panel.present(loud))
    panel.island.tapAlert()
    #expect(panel.expanded && panel.island.surface == .settings)
    #expect(panel.island.settings.status.sampling)
}

/// Deterministic picture of the status page for manual review. Writes only with ATOLL_RENDER_DIR set.
@MainActor @Test func renderStatusPage() throws {
    _ = NSApplication.shared
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let settings = Settings(Preferences(folder: folder), check: { true }) {}
    settings.appearance = NSAppearance(named: .darkAqua)
    settings.select(.system)
    settings.update()
    // Reveal without `show(true)` so no live sample replaces the fixtures.
    settings.isHidden = false
    settings.status.isHidden = false
    #expect(!settings.status.sampling)
    let samples: [(String, SystemSnapshot)] = [
        (
            "status-calm",
            SystemSnapshot(
                cpu: 0.23, memoryUsed: gib * 112 / 10, memoryTotal: 16 * gib, freePercent: 36, pressure: .warning,
                swapUsed: 1_228 * mib, swapTotal: 2 * gib, diskFree: 120_400_000_000, diskTotal: 494_000_000_000,
                battery: Battery(level: 86, charging: true, external: true, charged: false), thermal: .nominal,
                uptime: 3 * 86400 + 4 * 3600,
                top: [
                    ProcessUsage(name: "Android Studio", bytes: 3_300 * mib),
                    ProcessUsage(name: "Google Chrome", bytes: 1_300 * mib),
                    ProcessUsage(name: "Atoll", bytes: 28 * mib),
                ])
        ),
        (
            "status-tight",
            SystemSnapshot(
                cpu: 0.91, memoryUsed: gib * 148 / 10, memoryTotal: 16 * gib, freePercent: 18, pressure: .warning,
                swapUsed: 5 * gib, swapTotal: 6 * gib, diskFree: 38_000_000_000, diskTotal: 494_000_000_000,
                battery: Battery(level: 41, charging: false, external: false, charged: false), thermal: .serious,
                uptime: 9 * 86400,
                top: [
                    ProcessUsage(name: "Android Studio", bytes: 7_200 * mib),
                    ProcessUsage(name: "qemu-system-aarch64", bytes: 2_900 * mib),
                    ProcessUsage(name: "Google Chrome", bytes: 1_900 * mib),
                ])
        ),
    ]
    for (name, sample) in samples {
        settings.status.apply(sample)
        #expect(settings.status.accessibilityLabel()?.contains("CPU") == true)
        guard let directory = ProcessInfo.processInfo.environment["ATOLL_RENDER_DIR"] else { continue }
        let host = Canvas(frame: CGRect(x: 0, y: 0, width: 514, height: 172))
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.black.cgColor
        host.appearance = NSAppearance(named: .darkAqua)
        host.addSubview(settings)
        defer { settings.removeFromSuperview() }
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let image = try #require(rep.representation(using: .png, properties: [:]))
        try image.write(to: URL(fileURLWithPath: directory).appendingPathComponent(name + ".png"))
    }
}

@MainActor @Test func unknownProbeValuesStayUnknown() {
    let empty = SystemSnapshot()
    let values = SystemStatus.Values(empty)
    #expect(values.swap == "—")
    #expect(values.battery == "—")
    #expect(SystemStatus.summary(empty).contains("内存压力—"))
    #expect(SystemStatus.summary(empty).contains("内存 —"))
    #expect(SystemStatus.Values(SystemSnapshot(swapUsed: 0, swapTotal: 0)).swap == "未使用")
}

@MainActor @Test(arguments: [true, false])
func memoryRecoveryOrDisableClosesVisibleAndQueuedInterrupt(disable: Bool) async throws {
    _ = NSApplication.shared
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let prefs = Preferences(folder: folder)
    let media = Media(favorites: Favorites(trusted: { false }))
    let panel = Panel(screen: try #require(NSScreen.screens.first), media: media, preferences: prefs)
    defer { panel.close() }
    let app = AppDelegate(preferences: prefs, panels: [panel], sampler: SystemSampler { _ in [] },
        currentPressure: { .critical })
    prefs.changed = { [weak app] in app?.watchMemory() }
    app.memoryChanged(.critical)
    await app.memorySample?.value
    #expect(panel.island.alert?.source == MemoryAlert.source)
    panel.island.open()
    if disable { try prefs.toggleMemoryAlerts() } else { app.memoryChanged(.normal) }
    #expect(panel.island.alert == nil && panel.canPresent)

    let other = Alert(id: "other", source: "feishu", priority: .interrupt, title: "other")
    #expect(panel.present(other))
    let nextPrefs = Preferences(folder: folder.appendingPathComponent("next"))
    let next = AppDelegate(preferences: nextPrefs,
        panels: [panel], sampler: SystemSampler { _ in [] }, currentPressure: { .critical })
    nextPrefs.changed = { [weak next] in next?.watchMemory() }
    next.memoryChanged(.critical)
    await next.memorySample?.value
    if disable {
        try nextPrefs.toggleMemoryAlerts()
    } else {
        next.memoryChanged(.normal)
    }
    #expect(panel.island.alert == other)
    panel.finishAlert(open: false)
    next.presentNext()
    #expect(panel.canPresent)
}

@MainActor @Test(arguments: ["recover", "disable", "event"])
func pressureScanLeavesMainActorResponsiveAndDropsLateResults(change: String) async throws {
    _ = NSApplication.shared
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let prefs = Preferences(folder: folder)
    let panel = Panel(screen: try #require(NSScreen.screens.first), media: Media(), preferences: prefs)
    defer { panel.close() }
    let (started, signal) = AsyncStream<Void>.makeStream()
    let release = DispatchSemaphore(value: 0)
    let sampler = SystemSampler { limit in
        #expect(limit == 1)
        #expect(!Thread.isMainThread)
        signal.yield()
        #expect(release.wait(timeout: .now() + 3) == .success)
        return [ProcessUsage(name: "Example", bytes: gib)]
    }
    var pressure = MemoryPressure.critical
    let app = AppDelegate(preferences: prefs, panels: [panel], sampler: sampler, currentPressure: { pressure })
    app.memoryChanged(.critical)
    let scan = try #require(app.memorySample)
    var iterator = started.makeAsyncIterator()
    _ = await iterator.next()
    #expect(panel.canPresent)
    switch change {
    case "disable": try prefs.toggleMemoryAlerts()
    case "event": app.memoryChanged(.normal)
    default: pressure = .normal
    }
    release.signal()
    await scan.value
    #expect(panel.canPresent)
}

@MainActor @Test func cpuPreservesLastValueAcrossRestartWithoutZeroFlash() async throws {
    _ = NSApplication.shared
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let prefs = Preferences(folder: folder)
    let sequence = [
        CPUTicks(user: 100, system: 0, idle: 100, nice: 0),
        CPUTicks(user: 150, system: 0, idle: 150, nice: 0),  // 50%
        CPUTicks(user: 400, system: 0, idle: 600, nice: 0),  // fresh baseline after restart
        CPUTicks(user: 425, system: 0, idle: 675, nice: 0),  // 25%
    ]
    let lock = NSLock()
    nonisolated(unsafe) var reads = 0
    let sampler = SystemSampler(
        scan: { _ in [] },
        ticks: {
            lock.lock()
            defer { lock.unlock() }
            let index = min(reads, sequence.count - 1)
            reads += 1
            return sequence[index]
        })
    let status = SystemStatus(prefs, sampler: sampler)
    defer { status.stop() }
    #expect(SystemStatus.firstDelay == 0.2)
    #expect(SystemStatus.interval == 2)
    // Cold start has no historical CPU yet and shows placeholder.
    #expect(status.snapshot == nil)
    #expect(SystemStatus.Values(status.snapshot).cpu == "—")

    status.start()
    let waitFirst = ContinuousClock.now.advanced(by: .seconds(2))
    while status.snapshot == nil && ContinuousClock.now < waitFirst {
        try await Task.sleep(for: .milliseconds(10))
    }
    // Cold-start baseline sample leaves CPU as placeholder until the first delta arrives.
    #expect(status.snapshot != nil)
    #expect(status.snapshot?.cpu == nil)
    #expect(SystemStatus.Values(status.snapshot).cpu == "—")

    let waitInitialCPU = ContinuousClock.now.advanced(by: .seconds(2))
    while status.snapshot?.cpu == nil && ContinuousClock.now < waitInitialCPU {
        try await Task.sleep(for: .milliseconds(20))
    }
    let firstCPU = try #require(status.snapshot?.cpu)
    #expect(abs(firstCPU - 0.5) < 1e-9)
    #expect(SystemStatus.Values(status.snapshot).cpu == "50%")

    // Leaving and re-entering must keep the previous CPU until the ~200ms fresh delta arrives.
    status.stop()
    #expect(!status.sampling)
    #expect(status.snapshot?.cpu == firstCPU)

    let restarted = ContinuousClock.now
    status.start()
    #expect(status.sampling)
    #expect(status.snapshot?.cpu == firstCPU)

    let waitBaseline = ContinuousClock.now.advanced(by: .seconds(1))
    while ContinuousClock.now < waitBaseline {
        let count = lock.withLock { reads }
        if count >= 3 { break }
        try await Task.sleep(for: .milliseconds(10))
    }
    // Even after the post-reset baseline sample returns cpu == nil, snapshot.cpu stays at 50%.
    try await Task.sleep(for: .milliseconds(30))
    let kept = try #require(status.snapshot?.cpu)
    #expect(abs(kept - 0.5) < 1e-9)
    #expect(SystemStatus.Values(status.snapshot).cpu == "50%")

    let waitFresh = ContinuousClock.now.advanced(by: .seconds(2))
    while abs((status.snapshot?.cpu ?? 0) - 0.5) < 1e-9 && ContinuousClock.now < waitFresh {
        try await Task.sleep(for: .milliseconds(20))
    }
    let fresh = try #require(status.snapshot?.cpu)
    #expect(abs(fresh - 0.25) < 1e-9)
    #expect(SystemStatus.Values(status.snapshot).cpu == "25%")
    #expect(restarted.duration(to: .now) < .seconds(1))
}

@MainActor @Test func longProcessNamesLeaveRoomForAllThreeReadings() {
    let rows = [
        ProcessUsage(name: "Gradle", bytes: 3 * gib),
        ProcessUsage(name: String(repeating: "Renderer", count: 12), bytes: 2 * gib),
        ProcessUsage(name: "Google Chrome", bytes: 500 * mib),
    ]
    let text = SystemStatus.fittedTop(rows)
    #expect(Typeface.width(text, font: Typeface.font(12)) <= SystemStatus.footerWidth)
    #expect(text.contains("Gradle ≈3 GB") && text.contains("… ≈2 GB") && text.hasSuffix("≈500 MB"))
}

@Test func javaBuildProcessesUseArgumentsInsteadOfTheRuntimeBundle() {
    let java = "/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/java"
    for main in [
        "org.gradle.launcher.daemon.bootstrap.GradleDaemon", "org.gradle.wrapper.GradleWrapperMain",
        "org.jetbrains.kotlin.daemon.KotlinCompileDaemon", "GradleDaemon", "KotlinCompileDaemon",
        "worker.org.gradle.process.internal.worker.GradleWorkerMain", "org.jetbrains.kotlin.cli.jvm.K2JVMCompiler",
    ] {
        #expect(ProcessUsage.group(path: java, arguments: [java, "-Xmx4G", main]) == "Gradle")
        #expect(ProcessUsage.group(path: "/usr/bin/java", arguments: [main]) == "Gradle")
    }
    #expect(ProcessUsage.group(path: java, arguments: ["-Dorg.gradle.test=1", "org.example.Main"]) == "java")
    #expect(ProcessUsage.group(path: java) == "java")
    #expect(ProcessUsage.group(path: "/bin/node", arguments: ["GradleDaemon"]) == "node")
}

@Test func processArgumentsStopBeforeEnvironment() {
    var bytes = withUnsafeBytes(of: Int32(3)) { Array($0) }
    bytes += Array("/bin/java\0\0\0java\0\0Main\0org.gradle.Daemon\0".utf8)
    #expect(SystemProbe.arguments(bytes[...]) == ["java", "", "Main"])
    #expect(SystemProbe.arguments(bytes.prefix(3)) == [])
    #expect(SystemProbe.arguments(bytes.prefix(10)) == [])
}

@Test func memoryEstimatesBoundEachProcessBeforeGrouping() {
    let rows = [
        ProcessUsage(name: "Gradle", bytes: ProcessUsage.residentEstimate(footprint: 7 * gib, resident: 2 * gib)),
        ProcessUsage(name: "Gradle", bytes: ProcessUsage.residentEstimate(footprint: mib, resident: 4 * gib)),
        ProcessUsage(name: "node", bytes: ProcessUsage.residentEstimate(footprint: 5 * gib, resident: 3 * gib)),
        ProcessUsage(name: "idle", bytes: ProcessUsage.residentEstimate(footprint: gib, resident: 0)),
    ]
    #expect(ProcessUsage.top(rows, limit: 3) == [
        ProcessUsage(name: "node", bytes: 3 * gib), ProcessUsage(name: "Gradle", bytes: 2 * gib + mib),
    ])
    #expect(ProcessUsage.top(rows, limit: 0).isEmpty)
}
