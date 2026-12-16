import AppKit
import AtollCore
import OSLog

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let media = Media(controlling: true)
    private let preferences = Preferences(
        folder: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".atoll"))
    private var panels: [Panel] = []
    private var monitors: [Any] = []
    private var watcher: DirectoryWatch?
    private var items: [Todo] = []
    private var deadline: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Logger(subsystem: "app.atoll.island", category: "startup").notice(
            "Accessibility trusted: \(AXIsProcessTrusted(), privacy: .public)")
        media.autoPause = preferences.autoPause
        preferences.changed = { [weak self] in
            guard let self else { return }
            self.media.autoPause = self.preferences.autoPause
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
            watcher = try DirectoryWatch(folder: folder) { [weak self] items in
                DispatchQueue.main.async { self?.update(items) }
            }
        } catch { NSLog("Todo directory unavailable: %@", error.localizedDescription) }
        media.start()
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

    @objc private func rebuild() {
        for panel in panels {
            panel.collapse()
            panel.close()
        }
        panels = NSScreen.screens.map { screen in
            let panel = Panel(screen: screen, media: media, preferences: preferences)
            panel.willOpen = { [weak self] in self?.panels.forEach { $0.collapse() } }
            panel.visibilityChanged = { [weak self] in self?.updateMonitors() }
            panel.setTasks(items)
            panel.orderFrontRegardless()
            return panel
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitors.forEach { NSEvent.removeMonitor($0) }
        deadline?.invalidate()
        media.stop()
        watcher = nil
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
