import AppKit
import AtollCore
import OSLog

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let media = Media(controlling: true)
    private let preferences: Preferences
    private var panels: [Panel]
    private var monitors: [Any] = []
    private var watcher: DirectoryWatch?
    private var items: [Todo] = []
    private var deadline: Timer?
    private var inbox = AlertInbox()
    private let alertFile: URL
    private let alertWriter = DispatchQueue(label: "atoll.alerts", qos: .userInitiated)
    private var pressureSource: DispatchSourceMemoryPressure?
    private var memoryPolicy = MemoryAlertPolicy()
    private let sampler: SystemSampler
    private let currentPressure: () -> MemoryPressure?
    private(set) var memorySample: Task<Void, Never>?

    init(
        preferences: Preferences = Preferences(
            folder: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".atoll")),
        alertFile: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".atoll").appendingPathComponent(AlertFile.name),
        panels: [Panel] = [], sampler: SystemSampler = SystemSampler(),
        currentPressure: @escaping () -> MemoryPressure? = SystemProbe.pressure
    ) {
        self.preferences = preferences
        self.alertFile = alertFile
        self.panels = panels
        self.sampler = sampler
        self.currentPressure = currentPressure
        super.init()
        panels.forEach { bindInbox(to: $0) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Logger(subsystem: "app.atoll.island", category: "startup").notice(
            "Accessibility trusted: \(AXIsProcessTrusted(), privacy: .public)")
        media.autoPause = preferences.autoPause
        preferences.changed = { [weak self] in
            guard let self else { return }
            self.media.autoPause = self.preferences.autoPause
            self.watchMemory()
            self.panels.forEach { $0.refresh() }
        }
        for name in [
            NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
        ] {
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(applicationChanged(_:)), name: name, object: nil)
        }
        media.changed = { [weak self] in self?.panels.forEach { $0.refresh() } }
        rebuild()
        NotificationCenter.default.addObserver(
            self, selector: #selector(rebuild),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".atoll")
        do {
            watcher = try DirectoryWatch(
                folder: folder,
                update: { [weak self] items in
                    DispatchQueue.main.async { self?.update(items) }
                },
                alerts: { [weak self] list in
                    DispatchQueue.main.async { self?.receive(list) }
                })
        } catch { NSLog("Todo directory unavailable: %@", error.localizedDescription) }
        media.start()
        watchMemory()
    }

    /// Kernel memory pressure events drive alerts; nothing polls while the island is idle.
    func watchMemory() {
        guard preferences.memoryAlerts else {
            pressureSource?.cancel()
            pressureSource = nil
            retractMemoryAlerts()
            return
        }
        guard pressureSource == nil else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let event = self.pressureSource?.data else { return }
                self.memoryChanged(
                    event.contains(.critical) ? .critical : event.contains(.warning) ? .warning : .normal)
            }
        }
        source.resume()
        pressureSource = source
    }

    private func retractMemoryAlerts() {
        memorySample?.cancel()
        memorySample = nil
        let changed = inbox.retract(source: MemoryAlert.source)
        // An interrupt leaves the inbox as soon as a panel takes it.
        for panel in panels where panel.island.alert?.source == MemoryAlert.source {
            panel.finishAlert(open: false)
        }
        if changed { publishAlerts() }
    }

    func memoryChanged(_ pressure: MemoryPressure) {
        guard preferences.memoryAlerts, pressure != .normal else {
            retractMemoryAlerts()
            return
        }
        memorySample?.cancel()
        memorySample = nil
        let free = SystemProbe.freePercent()
        // Only commit the cooldown if this sample actually produces a notification.
        var candidate = memoryPolicy
        let decision = candidate.decide(pressure, freePercent: free)
        Logger(subsystem: "app.atoll.island", category: "memory").notice(
            "Pressure \(pressure.text, privacy: .public) free \(free ?? -1, privacy: .public)%")
        guard decision == .quiet || decision == .interrupt else { return }
        memorySample = Task { [weak self, sampler] in
            let top = await sampler.largestProcess()
            guard let self, !Task.isCancelled else { return }
            self.memorySample = nil
            let latest = self.currentPressure()
            guard self.preferences.memoryAlerts, latest != .normal else {
                self.retractMemoryAlerts()
                return
            }
            guard latest == pressure,
                let alert = MemoryAlert.make(decision, freePercent: free, top: top)
            else { return }
            self.memoryPolicy = candidate
            self.inbox.post(alert)
            self.publishAlerts()
        }
    }

    @objc private func applicationChanged(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
            app.bundleIdentifier == NetEaseMenu.bundleID
        else { return }
        if note.name == NSWorkspace.didTerminateApplicationNotification {
            media.quitPrimary()
        } else {
            media.refreshPrimary()
        }
    }

    private func updateMonitors() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        deadline?.invalidate()
        guard panels.contains(where: { $0.expanded }) else { return }
        scheduleDeadline()
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let releases: NSEvent.EventTypeMask = [.leftMouseUp, .rightMouseUp, .otherMouseUp]
        if let outside = NSEvent.addGlobalMonitorForEvents(
            matching: [clicks, releases, .scrollWheel],
            handler: { [weak self] event in
                MainActor.assumeIsolated {
                    guard let panel = self?.panels.first(where: { $0.expanded }) else { return }
                    if event.type == .scrollWheel {
                        _ = panel.routeScroll(event, global: true)
                    } else if [.leftMouseUp, .rightMouseUp, .otherMouseUp].contains(event.type) {
                        if !panel.pointerInside { panel.pointerLeft() }
                    } else if !panel.pointerInside {
                        panel.collapse()
                    }
                }
            })
        {
            monitors.append(outside)
        }
        if AXIsProcessTrusted(),
            let keys = NSEvent.addGlobalMonitorForEvents(
                matching: .keyDown,
                handler: { [weak self] event in
                    MainActor.assumeIsolated { self?.key(event) }
                })
        {
            monitors.append(keys)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: [clicks, .keyDown, .scrollWheel],
            handler: { [weak self] event in
                let consumed = MainActor.assumeIsolated {
                    if event.type == .scrollWheel {
                        let panel = self?.panels.first(where: { $0.expanded })
                        return panel?.routeScroll(event, global: false) == true
                    } else if event.type == .keyDown {
                        self?.key(event)
                    } else {
                        self?.panels.filter { panel in
                            event.window !== panel || !panel.contains(event)
                        }.forEach { $0.collapse() }
                    }
                    return false
                }
                return consumed ? nil : event
            })
        {
            monitors.append(local)
        }
    }

    private func key(_ event: NSEvent) {
        guard let active = panels.first(where: { $0.expanded }),
            event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
        else { return }
        switch event.keyCode {
        case 53: active.collapse()
        case 126: active.select(music: true)
        case 125: active.select(music: false)
        case 123 where active.pointerInside: media.send(5)
        case 124 where active.pointerInside: media.send(4)
        case 49 where active.pointerInside && !event.isARepeat:
            media.togglePlayback()
        case 37 where event.window === active && !event.isARepeat: media.toggleFavorite()
        default: break
        }
    }

    private func update(_ list: [Todo]) {
        items = list
        panels.forEach { $0.setTasks(list) }
        scheduleDeadline()
    }

    func receive(_ list: [Alert]) {
        purge(inbox.sync(list))
        publishAlerts()
    }

    private func clearUnread() {
        do {
            try inbox.clearUnread(at: alertFile)
            publishAlerts()
        } catch {
            NSApp.presentError(error)
        }
    }

    private func publishAlerts() {
        panels.forEach { $0.setUnread(inbox.unread) }
        presentNext()
    }

    /// Interrupts appear one at a time on the menu bar display, and only while the island is closed.
    func presentNext() {
        guard let panel = panels.first, panel.canPresent, !panels.contains(where: { $0.expanded }),
            let alert = inbox.takeInterrupt()
        else { return }
        panel.present(alert)
    }

    private func purge(_ ids: Set<String>, priority: Alert.Priority = .interrupt) {
        guard !ids.isEmpty else { return }
        let file = alertFile
        alertWriter.async {
            do { try AlertFile.purge(ids, at: file, priority: priority) } catch {
                Logger(subsystem: "app.atoll.island", category: "alerts").error(
                    "Alert cleanup failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func scheduleDeadline() {
        guard panels.contains(where: { $0.expanded }) else { return }
        deadline?.invalidate()
        let now = Date.now
        let dates = items.filter { $0.bucket != .done }.compactMap(\.dueAt).filter { $0 > now }
        if let date = dates.map({
            $0.timeIntervalSince(now) > 3600 ? $0.addingTimeInterval(-3600) : min($0, now.addingTimeInterval(60))
        }).min() {
            deadline = Timer.scheduledTimer(withTimeInterval: max(0.1, date.timeIntervalSinceNow), repeats: false)
            { [weak self] _ in
                MainActor.assumeIsolated { if let self { self.update(self.items) } }
            }
        }
    }

    private func bindInbox(to panel: Panel) {
        panel.unreadOpened = { [weak self, weak panel] alert in
            guard let self, self.inbox.read(alert.id) != nil else { return }
            self.purge([alert.id], priority: .quiet)
            self.panels.filter { $0 !== panel }.forEach { $0.setUnread(self.inbox.unread) }
        }
        panel.commitSeen = { [weak self, weak panel] seen in
            guard let self else { return nil }
            do {
                try self.inbox.clearUnread(seen, at: self.alertFile)
                // The originating panel is already rendering its destination.
                self.panels.filter { $0 !== panel }.forEach { $0.setUnread(self.inbox.unread) }
                return self.inbox.unread
            } catch {
                Logger(subsystem: "app.atoll.island", category: "alerts").error(
                    "Seen alert cleanup failed: \(error.localizedDescription, privacy: .public)")
                return nil
            }
        }
        panel.island.clearUnread = { [weak self] in self?.clearUnread() }
    }

    @objc private func rebuild() {
        for panel in panels {
            panel.collapse()
            panel.finishAlert(open: false)
            panel.close()
        }
        panels = NSScreen.screens.map { screen in
            let panel = Panel(screen: screen, media: media, preferences: preferences)
            panel.willOpen = { [weak self] in self?.panels.forEach { $0.collapse() } }
            panel.visibilityChanged = { [weak self] in
                self?.updateMonitors()
                self?.presentNext()
            }
            panel.alertFinished = { [weak self] alert in
                self?.purge([alert.id])
                // Let the capsule settle before the next one appears.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self?.presentNext() }
            }
            bindInbox(to: panel)
            panel.setTasks(items)
            panel.setUnread(inbox.unread)
            panel.orderFrontRegardless()
            return panel
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        panels.forEach { $0.finishExposure() }
        monitors.forEach { NSEvent.removeMonitor($0) }
        deadline?.invalidate()
        pressureSource?.cancel()
        memorySample?.cancel()
        media.stop()
        watcher = nil
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
