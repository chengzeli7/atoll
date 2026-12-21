import AppKit
import AtollCore

@MainActor final class Panel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    let island: Island
    private let preferences: Preferences
    private let displayItem = NSMenuItem(title: "合上时展示播放内容", action: #selector(toggleDisplay), keyEquivalent: "")
    private var collapsed: Surface {
        if island.alert != nil { return .alert(notch: island.hardwareWidth > 0) }
        let pill = preferences.showPlayback && island.media.track != nil
        if !island.unread.isEmpty { return .unread(pill: pill) }
        return pill ? .pill : .idle
    }
    private let root = Canvas(frame: .zero)
    private let silhouette = CAShapeLayer()
    private let display: CGRect
    private var target: Surface?
    private var transitionID = 0
    /// Pointer location when the island collapsed under it. Hover reopens only after the pointer moves.
    private var swallowOrigin: CGPoint?
    private var beforeSettings = Surface.tasks(0)
    private let countdown = Countdown()
    var alertDwell: Duration = .milliseconds(2500)
    var alertFinished: (Alert) -> Void = { _ in }
    var unreadOpened: (Alert) -> Void = { _ in }
    var commitSeen: (Set<Alert>) -> [Alert]? = { _ in nil }
    private var exposure: UnreadExposure?
    private var visibleAfter = SuspendingClock.now
    var exposureTime: () -> SuspendingClock.Instant = { .now }
    var windowVisible: (NSWindow) -> Bool = { $0.isVisible && $0.occlusionState.contains(.visible) }
    var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private var screensAwake = true
    private var sessionActive = true
    static let morphDuration = 0.3
    private var wheel = WheelGesture()
    private let grace = ExitGrace()
    private var lastPage: PageSwitch.Tab?
    private var showingEmptyMusic = false
    var visibilityChanged: () -> Void = {}
    var willOpen: () -> Void = {}
    var expanded: Bool { island.surface.expanded }

    init(
        screen: NSScreen, media: Media,
        preferences: Preferences = Preferences(
            folder: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".atoll"))
    ) {
        self.preferences = preferences
        display = screen.frame
        island = Island(media, preferences: preferences)
        super.init(
            contentRect: Surface.idle.frame(on: display), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        hasShadow = false
        backgroundColor = .clear
        isMovable = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        contentView = root
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.black.cgColor
        root.layer?.mask = silhouette
        root.addSubview(island)
        island.safeTop = screen.safeAreaInsets.top
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            island.hardwareWidth = max(0, right.minX - left.maxX)
        }
        island.open = { [weak self] in
            guard let self else { return }
            if self.island.alert != nil {
                self.countdown.cancel()
                return
            }
            self.grace.cancel()
            if !self.expanded && self.island.overBadge(self.pointerInIsland) { return }
            self.expand()
        }
        island.leave = { [weak self] in
            guard let self else { return }
            if self.island.alert != nil {
                self.countdown.start(.milliseconds(400))
                return
            }
            self.pointerLeft()
        }
        island.tapAlert = { [weak self] in self?.finishAlert(open: true) }
        island.openInbox = { [weak self] in self?.showInbox() }
        island.readAlert = { [weak self] in self?.read($0) }
        countdown.fire = { [weak self] in self?.finishAlert(open: false) }
        island.openSettings = { [weak self] in self?.showSettings() }
        island.switchPage = { [weak self] in self?.select(music: $0) }
        island.hold = { [weak self] held in
            guard let self, self.island.tasks.frozen != held else { return }
            self.island.tasks.frozen = held
            if !held { self.refresh() }
        }
        island.clicked = { [weak self] item in
            guard let self, self.island.tasks.current(item), let url = item.action?.destination else { return }
            if NSWorkspace.shared.open(url) { self.collapse() }
        }
        let menu = NSMenu()
        displayItem.target = self
        menu.addItem(displayItem)
        island.repairAccess = { [weak self] in self?.showAccessibility() }
        let access = menu.addItem(withTitle: "设置辅助功能…", action: #selector(showAccessibility), keyEquivalent: "")
        access.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 Atoll", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        island.menu = menu
        root.menu = menu
        NotificationCenter.default.addObserver(
            self, selector: #selector(updateExposure), name: NSWindow.didChangeOcclusionStateNotification,
            object: self)
        for name in [
            NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
        ] {
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(workspaceChanged(_:)), name: name, object: nil)
        }
        refresh()
    }

    func contains(_ event: NSEvent) -> Bool {
        let point = root.convert(event.locationInWindow, from: nil)
        return Self.path(island.surface, in: root.bounds.width).contains(point)
    }

    func setTasks(_ list: [Todo]) {
        island.tasks.replace(list)
        refresh()
    }

    /// `status` opens settings on the machine status section, e.g. from a memory alert.
    func expand(inbox: Bool = false, status: Bool = false) {
        guard !expanded, island.alert == nil else { return }
        if let origin = swallowOrigin {
            let now = NSEvent.mouseLocation
            guard hypot(now.x - origin.x, now.y - origin.y) > 6 else { return }
            swallowOrigin = nil
        }
        wheel = WheelGesture()
        willOpen()
        if island.media.slots.active?.app != NetEaseMenu.bundleID { island.media.refreshPrimary() }
        island.tasks.frozen = false
        if status {
            island.settings.select(.system)
            if home != .settings { beforeSettings = home }
            render(.settings)
        } else if inbox && !island.unread.isEmpty {
            render(.inbox(island.unread.count))
        } else {
            let destination = home
            if destination == .music {
                showingEmptyMusic = island.media.track == nil
                lastPage = .music
            }
            render(destination)
        }
        visibilityChanged()
    }

    /// Shows live CPU and memory figures inside settings.
    func showSystemStatus() {
        guard expanded else { return }
        wheel = WheelGesture()
        if island.surface == .settings {
            island.settings.select(.system)
        } else {
            enterSettings(remember: false)
        }
    }

    private func enterSettings(remember: Bool = true) {
        beforeSettings = island.surface
        if remember { lastPage = .settings }
        render(.settings)
        island.resetScroll()
    }

    /// Last page the user stayed on; before an explicit visit, active playback opens music.
    var home: Surface {
        switch lastPage {
        case .music: .music
        case .tasks: .tasks(island.tasks.visible.count)
        case .settings: .settings
        case nil:
            island.media.slots.anyPlaying && !island.caption.placeholder
                ? .music : .tasks(island.tasks.visible.count)
        }
    }

    /// The gear toggles: a second click returns to the page that was open before settings.
    func showSettings() {
        guard expanded else { return }
        wheel = WheelGesture()
        if island.surface == .settings {
            switch beforeSettings {
            case .music: select(music: true, allowEmpty: true)
            case .inbox where !island.unread.isEmpty: render(.inbox(island.unread.count))
            default: select(music: false)
            }
            return
        }
        enterSettings()
    }

    func showInbox() {
        guard !island.unread.isEmpty else { return }
        swallowOrigin = nil
        if expanded {
            render(.inbox(island.unread.count))
        } else {
            grace.cancel()
            expand(inbox: true)
        }
    }

    func setUnread(_ list: [Alert]) {
        if exposure != nil { exposure?.retain(Set(list)) }
        island.unread = list
        refresh()
    }

    /// Opening an unread alert removes it at once; nothing is kept as read history.
    func read(_ alert: Alert) {
        island.unread.removeAll { $0.id == alert.id }
        exposure?.retain(Set(island.unread))
        unreadOpened(alert)
        if let url = alert.url, NSWorkspace.shared.open(url) {
            collapse()
        } else if alert.source == MemoryAlert.source {
            showSystemStatus()
        } else {
            refresh()
        }
    }

    var canPresent: Bool { !expanded && island.alert == nil }

    @discardableResult
    func present(_ alert: Alert) -> Bool {
        guard canPresent else { return false }
        island.alert = alert
        render(collapsed)
        countdown.start(alertDwell)
        return true
    }

    /// Ends the interrupt capsule. The alert is dropped here and never stored.
    func finishAlert(open: Bool) {
        guard let alert = island.alert else { return }
        countdown.cancel()
        island.alert = nil
        if open, let url = alert.url { NSWorkspace.shared.open(url) }
        // Tapping a memory alert opens the machine status it is about.
        let status = open && alert.url == nil && alert.source == MemoryAlert.source
        let small = collapsed
        swallowOrigin =
            !status && small.frame(on: display).contains(NSEvent.mouseLocation) ? NSEvent.mouseLocation : nil
        render(small)
        alertFinished(alert)
        if status { expand(status: true) }
    }

    func select(music: Bool, allowEmpty: Bool = false) {
        guard expanded, !music || allowEmpty || island.media.track != nil else { return }
        // A deliberate visit can show the placeholder even with no media session.
        showingEmptyMusic = music && island.media.track == nil
        lastPage = music ? .music : .tasks
        render(music ? .music : .tasks(island.tasks.visible.count))
        if music { island.resetScroll() }
    }

    func collapse() {
        guard expanded else { return }
        grace.cancel()
        finishExposure()
        let small = collapsed
        swallowOrigin = small.frame(on: display).contains(NSEvent.mouseLocation) ? NSEvent.mouseLocation : nil
        render(small)
        visibilityChanged()
        island.resetScroll()
    }

    @objc private func showAccessibility() {
        collapse()
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        if let pane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        {
            NSWorkspace.shared.open(pane)
        }
    }

    @objc private func toggleDisplay() {
        do { try preferences.toggle() } catch { NSApplication.shared.presentError(error) }
    }

    func refresh() {
        if island.media.track != nil { showingEmptyMusic = false }
        displayItem.state = preferences.showPlayback ? .on : .off
        if island.surface == .settings {
            render(.settings)
            return
        }
        if case .inbox = island.surface {
            if island.unread.isEmpty {
                let destination = home
                if destination == .music { showingEmptyMusic = island.media.track == nil }
                render(destination)
            } else {
                render(.inbox(island.unread.count))
            }
        } else if expanded {
            render(
                island.surface == .music && (island.media.track != nil || showingEmptyMusic)
                    ? .music : .tasks(island.tasks.visible.count)
            )
        } else {
            render(collapsed)
        }
    }

    private var pointerInIsland: CGPoint {
        island.convert(convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
    }

    var pointerInside: Bool {
        let point = root.convert(convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        return Self.path(island.surface, in: root.bounds.width).contains(point)
    }

    func pointerLeft() {
        guard expanded else {
            if !pointerInside { swallowOrigin = nil }
            return
        }
        grace.leave(
            inside: { [weak self] in self?.pointerInside != false },
            held: { [weak self] in NSEvent.pressedMouseButtons != 0 || self?.island.scrubber.dragging == true },
            collapse: { [weak self] in self?.collapse() })
    }

    func routeScroll(_ event: NSEvent, global: Bool) -> Bool {
        guard expanded, pointerInside else { return false }
        return handleScroll(event, global: global)
    }

    func wheelAction(_ event: NSEvent) -> WheelGesture.Result {
        guard let page = island.pages.selected else { return .pass }
        let list = island.scrollingTasks
        return wheel.route(
            dx: event.scrollingDeltaX, dy: event.scrollingDeltaY,
            precise: event.hasPreciseScrollingDeltas,
            atTop: list.map { $0.contentView.bounds.minY <= 1 } ?? true,
            atBottom: list.map { $0.contentView.bounds.maxY >= $0.rows.bounds.maxY - 1 } ?? true,
            momentum: !event.momentumPhase.isEmpty, began: event.phase.contains(.began),
            time: event.timestamp, page: page, phased: !event.phase.isEmpty)
    }

    func handleScroll(_ event: NSEvent, global: Bool) -> Bool {
        guard expanded, !island.scrubber.dragging else { return false }
        switch wheelAction(event) {
        case .switchPage(let destination):
            switch destination {
            case .music: select(music: true, allowEmpty: true)
            case .tasks: select(music: false)
            case .settings: enterSettings()
            }
            return true
        case .consume: return true
        case .pass:
            if let list = island.scrollingTasks {
                let local = island.convert(convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
                if global || event.window !== self || !list.frame.contains(local) {
                    list.scrollWheel(with: event)
                    return true
                }
            }
            return false
        }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .rightMouseDown, contains(event), let menu = island.menu {
            grace.cancel()
            NSMenu.popUpContextMenu(menu, with: event, for: island)
            if expanded && !pointerInside { pointerLeft() }
            return
        }
        if !expanded && event.type == .leftMouseDown { swallowOrigin = nil }
        super.sendEvent(event)
        if expanded && [.leftMouseUp, .rightMouseUp, .otherMouseUp].contains(event.type) && !pointerInside {
            pointerLeft()
        }
    }

    static func path(_ page: Surface, in width: CGFloat) -> CGPath {
        let l = (width - page.size.width) / 2
        let r = width - l
        let e = page.ear
        let b = page.corner
        let h = page.size.height
        let p = CGMutablePath()
        p.move(to: CGPoint(x: l - e, y: 0))
        p.addCurve(
            to: CGPoint(x: l, y: e), control1: CGPoint(x: l - e * 0.448, y: 0),
            control2: CGPoint(x: l, y: e * 0.448))
        p.addLine(to: CGPoint(x: l, y: h - b))
        p.addCurve(
            to: CGPoint(x: l + b, y: h), control1: CGPoint(x: l, y: h - b * 0.448),
            control2: CGPoint(x: l + b * 0.448, y: h))
        p.addLine(to: CGPoint(x: r - b, y: h))
        p.addCurve(
            to: CGPoint(x: r, y: h - b), control1: CGPoint(x: r - b * 0.448, y: h),
            control2: CGPoint(x: r, y: h - b * 0.448))
        p.addLine(to: CGPoint(x: r, y: e))
        p.addCurve(
            to: CGPoint(x: r + e, y: 0), control1: CGPoint(x: r, y: e * 0.448),
            control2: CGPoint(x: r + e * 0.448, y: 0))
        p.closeSubpath()
        return p
    }

    private func position(_ page: Surface, in area: CGSize) {
        let frame = CGRect(
            x: display.midX - area.width / 2, y: display.maxY - area.height,
            width: area.width, height: area.height)
        if self.frame != frame { setFrame(frame, display: false) }
        silhouette.frame = CGRect(origin: .zero, size: area)
        silhouette.path = Self.path(page, in: area.width)
        island.frame = CGRect(
            x: (area.width - page.size.width) / 2, y: 0,
            width: page.size.width, height: page.size.height)
    }

    @objc func workspaceChanged(_ notification: Notification) {
        switch notification.name {
        case NSWorkspace.screensDidSleepNotification: screensAwake = false
        case NSWorkspace.screensDidWakeNotification: screensAwake = true
        case NSWorkspace.sessionDidResignActiveNotification: sessionActive = false
        case NSWorkspace.sessionDidBecomeActiveNotification: sessionActive = true
        default: return
        }
        updateExposure()
    }

    @objc private func updateExposure() {
        guard exposure != nil, case .inbox = island.surface else { return }
        let rows = island.inbox.rows
        let visible = screensAwake && sessionActive && windowVisible(self) && !rows.isHiddenOrHasHiddenAncestor
            ? rows.visibleAlerts(in: rows.visibleRect) : []
        exposure?.update(visible: visible, at: max(exposureTime(), visibleAfter))
    }

    func finishExposure() {
        guard var session = exposure else { return }
        exposure = nil
        island.inbox.viewportChanged = {}
        let seen = session.finish(at: exposureTime())
        if !seen.isEmpty, let remaining = commitSeen(seen) { island.unread = remaining }
    }

    override func close() {
        finishExposure()
        super.close()
    }

    private func render(_ page: Surface) {
        let inboxPage = if case .inbox = page { true } else { false }
        if !inboxPage { finishExposure() }
        let wasExpanded = expanded
        defer {
            if inboxPage {
                if exposure == nil {
                    let delay = reduceMotion()
                        ? 0 : (wasExpanded ? Island.pageDuration : Self.morphDuration)
                    visibleAfter = exposureTime() + .seconds(delay)
                    exposure = UnreadExposure()
                    island.inbox.viewportChanged = { [weak self] in self?.updateExposure() }
                }
                updateExposure()
            }
        }
        let old = target ?? page
        target = page
        if (old == .music) != (page == .music) {
            island.media.favorites.setVisible(page == .music)
        }
        guard old.size != page.size || island.frame.isEmpty else {
            island.refresh(page)
            return
        }
        transitionID += 1
        let ticket = transitionID
        let reduced = reduceMotion()
        let animate = old != page && !reduced
        let finalSize = CGSize(width: page.size.width + 2 * page.ear, height: page.size.height)
        let area =
            animate
            ? CGSize(width: max(frame.width, finalSize.width), height: max(frame.height, finalSize.height))
            : finalSize
        let start = silhouette.presentation()?.path
        let sameWidth = area.width == frame.width
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if animate && area != finalSize {
            // Shrink the window only after the silhouette has settled, in the same frame as the layers.
            CATransaction.setCompletionBlock { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.transitionID == ticket else { return }
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    self.position(page, in: finalSize)
                    CATransaction.commit()
                }
            }
        }
        position(page, in: area)
        island.refresh(page)
        if animate {
            let spring = CASpringAnimation(keyPath: "path")
            spring.mass = 1
            spring.stiffness = 400
            spring.damping = 32
            spring.initialVelocity = 0
            spring.fromValue = sameWidth ? start ?? Self.path(old, in: area.width) : Self.path(old, in: area.width)
            spring.toValue = silhouette.path
            spring.duration = Self.morphDuration
            silhouette.add(spring, forKey: "shape")
        }
        CATransaction.commit()
    }
}
