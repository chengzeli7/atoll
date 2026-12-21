import AppKit
import AtollCore

@MainActor private final class Viewport: Canvas {
    var render: () -> Void = {}
    override func draw(_ dirtyRect: NSRect) { render() }
}

@MainActor final class Island: Canvas {
    let media: Media
    let scrubber: Scrubber
    private let preferences: Preferences
    private var mountedScroll: TaskScroll?
    var scroll: TaskScroll {
        if let mountedScroll { return mountedScroll }
        let view = TaskScroll(frame: .zero)
        view.isHidden = true
        view.hold = { [weak self] in self?.hold($0) }
        view.rows.clicked = { [weak self] in self?.clicked($0) }
        viewport.addSubview(view)
        mountedScroll = view
        return view
    }
    var scrollingTasks: TaskScroll? {
        guard let view = mountedScroll, !view.isHidden,
            view.rows.bounds.height > view.contentView.bounds.height else { return nil }
        return view
    }
    func resetScroll() { mountedScroll?.reset() }
    var hold: (Bool) -> Void = { _ in }
    var clicked: (Todo) -> Void = { _ in }
    var openSettings: () -> Void = {}
    var accessStatus: () -> Bool = { AXIsProcessTrusted() }
    private var options: Settings?
    var settings: Settings {
        if let options { return options }
        let page = Settings(preferences, check: accessStatus) { [weak self] in self?.repairAccess() }
        viewport.addSubview(page)
        options = page
        return page
    }
    private var strip: SourceStrip?
    /// Interrupt currently shown in the collapsed capsule. Cleared for good once dismissed.
    var alert: Alert?
    var unread: [Alert] = []
    var tapAlert: () -> Void = {}
    var openInbox: () -> Void = {}
    var readAlert: (Alert) -> Void = { _ in }
    var clearUnread: () -> Void = {}
    private(set) lazy var clearButton: Control = {
        let button = Control(CGRect(x: 428, y: 19, width: 68, height: 24), "清空未读", rest: 0.09, hover: 0.18) {
            [weak self] in
            self?.clearUnread()
        }
        button.isHidden = true
        button.imagePosition = .noImage
        button.title = "清空未读"
        button.font = .systemFont(ofSize: 11, weight: .medium)
        button.contentTintColor = ink(0.85)
        return button
    }()
    private var mountedInbox: AlertScroll?
    var inbox: AlertScroll {
        if let mountedInbox { return mountedInbox }
        let view = AlertScroll(frame: .zero)
        view.isHidden = true
        view.rows.clicked = { [weak self] in self?.readAlert($0) }
        viewport.addSubview(view)
        viewport.addSubview(clearButton)
        mountedInbox = view
        return view
    }

    let cover = CALayer()
    private let viewport = Viewport(frame: .zero)
    private var priorLiked = false
    private(set) lazy var pages = PageSwitch(settings: { [weak self] in self?.openSettings() }) {
        [weak self] music in self?.switchPage(music)
    }
    let wave = Spectrum()
    var switchPage: (Bool) -> Void = { _ in }
    var open: () -> Void = {}
    var repairAccess: () -> Void = {}
    private lazy var accessButton: Control = {
        let button = Control(CGRect(x: 168, y: 50, width: 120, height: 22), "设置辅助功能", rest: 0.08) { [weak self] in
            self?.repairAccess()
        }
        button.imagePosition = .noImage
        button.title = "设置辅助功能…"
        button.font = .systemFont(ofSize: 11, weight: .medium)
        button.contentTintColor = ink(0.85)
        return button
    }()
    var leave: () -> Void = {}
    var surface = Surface.idle
    var tasks = TodoList()
    var hardwareWidth: CGFloat = 0
    var safeTop: CGFloat = 0
    private var urgent: Int { tasks.visible.filter { $0.bucket == .needsYou }.count }
    private var playing: Bool { media.track?.playing == true }

    private lazy var heart = Control(CGRect(x: 478, y: 19, width: 34, height: 34), "喜欢") { [weak self] in
        self?.media.toggleFavorite()
    }
    private lazy var previous = Control(CGRect(x: 254, y: 108, width: 38, height: 38), "上一首") { [weak self] in
        self?.media.send(5)
    }
    private lazy var play = Control(CGRect(x: 318, y: 106, width: 42, height: 42), "播放", rest: 1, hover: 1) {
        [weak self] in
        guard let self else { return }
        self.media.togglePlayback()
    }
    private lazy var next = Control(CGRect(x: 386, y: 108, width: 38, height: 38), "下一首") { [weak self] in
        self?.media.send(4)
    }
    init(_ media: Media, preferences: Preferences) {
        self.preferences = preferences
        self.media = media
        scrubber = Scrubber(media)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        appearance = NSAppearance(named: .darkAqua)
        cover.contentsGravity = .resizeAspectFill
        cover.masksToBounds = true
        cover.borderColor = ink(0.14).cgColor
        cover.borderWidth = 0.5
        viewport.wantsLayer = true
        viewport.layer?.masksToBounds = true
        viewport.render = { [weak self] in self?.drawContent() }
        addSubview(viewport)
        viewport.addSubview(scrubber)
        viewport.layer?.addSublayer(cover)
        viewport.layer?.addSublayer(wave)
    }
    private var mounted = false
    private func mountControls() {
        mounted = true
        addSubview(pages)
        viewport.addSubview(accessButton)
        for view in [heart, previous, play, next] {
            viewport.addSubview(view)
        }
        previous.icon("backward.fill", size: 13, color: ink(0.92))
        next.icon("forward.fill", size: 13, color: ink(0.92))
    }
    required init?(coder: NSCoder) { nil }
    override func mouseDown(with event: NSEvent) {
        guard !surface.expanded else { return }
        if surface.isAlert {
            tapAlert()
        } else if overBadge(convert(event.locationInWindow, from: nil)) {
            openInbox()
        } else {
            open()
        }
    }
    override func mouseEntered(with event: NSEvent) { open() }
    override func mouseMoved(with event: NSEvent) { if !surface.expanded { open() } }

    /// The unread mark only opens on click, so hovering it must not expand the island.
    func overBadge(_ point: CGPoint) -> Bool {
        guard case .unread = surface else { return false }
        return point.x >= bounds.width - 44 && bounds.contains(point)
    }
    var badgeCenter: CGPoint { CGPoint(x: bounds.width - (unread.count > 9 ? 26 : 22), y: 16) }
    override func mouseExited(with event: NSEvent) { leave() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [
                    .activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved, .enabledDuringMouseDrag,
                ],
                owner: self))
    }

    private func updateControls(_ page: Surface, music: Bool) {
        for view in [heart, previous, play, next] { view.isHidden = !music }
        play.icon(playing ? "pause.fill" : "play.fill", size: 13, color: .black)
        play.toolTip = playing ? "暂停" : "播放"
        play.setAccessibilityLabel(play.toolTip)
        play.isEnabled =
            media.needsTargetedTransport
            || (media.canSend
                && (media.track?.supports(playing ? 1 : 0) == true || media.track?.supports(2) == true))
        previous.isEnabled = media.canSend && media.track?.supports(5) == true
        next.isEnabled = media.canSend && media.track?.supports(4) == true
        if page.expanded {
            let tab: PageSwitch.Tab? =
                switch page {
                case .music: .music
                case .settings: .settings
                case .tasks: .tasks
                default: nil
                }
            pages.show(
                tab: tab, available: media.track != nil, playing: playing, color: accent,
                urgent: urgent, count: tasks.visible.count)
        } else {
            pages.hide()
        }
        let supported =
            media.track?.bundleIdentifier == NetEaseMenu.bundleID
            || media.track?.bundleIdentifier == "com.apple.Music" || media.track?.supports(106) == true
        accessButton.isHidden = !music || !media.favorites.needsAccess
        heart.isHidden = !music || !supported
        heart.isEnabled = !media.favorites.busy
        let liked = media.favorites.liked ?? media.track?.isLiked ?? false
        heart.toolTip = media.favorites.message ?? (liked ? "取消喜欢" : "喜欢歌曲")
        heart.setAccessibilityLabel(heart.toolTip)
        heart.icon(
            liked ? "heart.fill" : "heart", size: 17,
            color: liked ? NSColor(srgbRed: 0.95, green: 0.27, blue: 0.37, alpha: 1) : ink(0.5))
        if liked && !priorLiked && !heart.isHidden && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let pop = CAKeyframeAnimation(keyPath: "transform.scale")
            pop.values = [0.7, 1.22, 1]
            pop.keyTimes = [0, 0.45, 1]
            pop.duration = 0.46
            heart.layer?.add(pop, forKey: "favorite")
        }
        priorLiked = liked
    }

    private var accent: CGColor { artwork?.color ?? SpectrumColor.normalized(hue: 196) }
    /// Cover shown on the island; nil falls back to the dark default card.
    var artwork: Artwork? { caption.placeholder ? nil : media.artwork }
    var caption: Caption {
        Caption(title: media.track?.title, artist: media.track?.artist, source: source, playing: playing)
    }
    private var titleWidth: CGFloat {
        let title = caption.title
        return min(
            277,
            ceil(
                (title as NSString).size(withAttributes: [
                    .font: NSFont.systemFont(ofSize: 18, weight: .semibold)
                ]).width))
    }
    private var titleY: CGFloat { max(25, min(34, safeTop)) }

    func refresh(_ page: Surface) {
        let music = page == .music
        let list = if case .tasks = page { true } else { false }
        let unreadPage = if case .inbox = page { true } else { false }
        let wasUnreadPage = if case .inbox = surface { true } else { false }
        let switchPages =
            page.expanded && surface.expanded
            && ((surface == .music) != music || (surface == .settings) != (page == .settings)
                || wasUnreadPage != unreadPage)
        let enteringList = list && (switchPages || !surface.expanded)
        let morph = page != surface && (page.expanded != surface.expanded || page.isAlert != surface.isAlert)
        let previousTab = switchPages ? pages.selected : nil
        surface = page
        if page.expanded && !mounted { mountControls() }
        if mounted { updateControls(page, music: music) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        viewport.frame = CGRect(x: 0, y: 0, width: page.expanded ? 514 : bounds.width, height: bounds.height)
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if switchPages && !reduced {
            let slide = CATransition()
            slide.type = .push
            slide.subtype = previousTab?.previous == pages.selected ? .fromBottom : .fromTop
            slide.duration = Self.pageDuration
            slide.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            viewport.layer?.add(slide, forKey: "page")
        } else if !page.expanded {
            viewport.layer?.removeAnimation(forKey: "page")
        }
        if morph && !reduced {
            reveal(viewport.layer, expanding: page.expanded)
            if page.expanded { reveal(pages.layer, expanding: true) }
        }
        scrubber.isHidden = !music
        scrubber.refresh(active: music)
        if page == .settings { settings.show(true) } else { options?.show(false) }
        if case .inbox(let count) = page {
            inbox.isHidden = false
            clearButton.isHidden = count == 0
            inbox.frame = CGRect(x: 18, y: 48, width: 490, height: 124)
            if inbox.rows.items != unread { inbox.rows.items = unread }
            if !wasUnreadPage {
                inbox.contentView.scroll(to: .zero)
                inbox.reflectScrolledClipView(inbox.contentView)
            }
        } else {
            mountedInbox?.isHidden = true
            if mountedInbox != nil { clearButton.isHidden = true }
        }
        if music && media.slots.dual && !media.favorites.needsAccess {
            if strip == nil {
                let bar = SourceStrip(media: media)
                viewport.addSubview(bar)
                strip = bar
            }
            strip?.frame.origin.y = min(57, titleY + 26)
            strip?.isHidden = false
            strip?.refresh()
        } else {
            strip?.isHidden = true
        }
        if !list || tasks.visible.isEmpty {
            mountedScroll?.isHidden = true
            mountedScroll?.rows.stopActivity()
        } else {
            scroll.isHidden = false
            scroll.rows.needsDisplay = true
            scroll.frame = CGRect(x: 18, y: 48, width: 490, height: 124)
            if scroll.rows.items != tasks.visible { scroll.rows.items = tasks.visible }
            if enteringList {
                scroll.contentView.scroll(to: .zero)
                scroll.reflectScrolledClipView(scroll.contentView)
            }
            scroll.updateFade()
        }
        let compact = page == .pill || page == .unread(pill: true)
        let visible = music || compact
        cover.isHidden = !visible
        if visible {
            let side: CGFloat = music ? 124 : 19
            let origin = music ? CGPoint(x: 24, y: 24) : CGPoint(x: hardwareWidth > 0 ? 4 : 9, y: 6.5)
            cover.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            cover.position = CGPoint(x: origin.x + side / 2, y: origin.y + side / 2)
            cover.cornerRadius = music ? 16 : 5.5
            let scale: CGFloat = music && !playing ? 0.92 : 1
            cover.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
            let image = artwork?.image
            if (cover.contents as AnyObject?) !== image {
                if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    let fade = CATransition()
                    fade.duration = 0.52
                    fade.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
                    cover.add(fade, forKey: "art")
                }
                cover.contents = image
            }
            if (music && !caption.placeholder) || page == .pill {
                let center = music ? CGPoint(x: 168 + titleWidth + 16, y: titleY + 12) : CGPoint(x: 218, y: 16)
                wave.show(at: center, playing: playing, color: accent, mini: false)
            } else {
                wave.stop()
            }
        } else {
            wave.stop()
        }
        viewport.needsDisplay = true
    }

    static let pageDuration = 0.26

    /// Light fade and scale so content arrives with the silhouette instead of snapping in.
    private func reveal(_ layer: CALayer?, expanding: Bool) {
        guard let layer else { return }
        let scale: CGFloat = expanding ? 0.95 : 0.9
        let dx = (0.5 - layer.anchorPoint.x) * layer.bounds.width
        let dy = (0.5 - layer.anchorPoint.y) * layer.bounds.height
        let shrink = CATransform3DConcat(
            CATransform3DConcat(CATransform3DMakeTranslation(-dx, -dy, 0), CATransform3DMakeScale(scale, scale, 1)),
            CATransform3DMakeTranslation(dx, dy, 0))
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        let zoom = CABasicAnimation(keyPath: "transform")
        zoom.fromValue = NSValue(caTransform3D: shrink)
        zoom.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        let group = CAAnimationGroup()
        group.animations = [fade, zoom]
        group.duration = expanding ? 0.24 : 0.2
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
        layer.add(group, forKey: "morph")
    }

    private var source: String {
        switch media.track?.bundleIdentifier {
        case NetEaseMenu.bundleID: "网易云音乐"
        case "com.apple.Music": "Apple Music"
        case "com.spotify.client": "Spotify"
        default: ""
        }
    }

    private func drawContent() {
        let title = media.track?.title ?? ""
        switch surface {
        case .idle, .settings: return
        case .unread(let pill):
            if pill {
                let start: CGFloat = hardwareWidth > 0 ? 27 : 36
                let end = hardwareWidth > 0 ? bounds.width / 2 - 2 - hardwareWidth / 2 : bounds.width - 58
                if end - start >= 12 {
                    label(
                        title, CGRect(x: start, y: 0, width: end - start, height: 32), 12, color: ink(0.86),
                        weight: .medium)
                }
            }
            drawUnreadMark()
        case .alert(let notch):
            guard let alert else { return }
            let top: CGFloat = notch ? (safeTop > 0 ? safeTop + 3 : 36) : 4
            drawSymbol(symbol(for: alert.source), center: CGPoint(x: 26, y: top + 14), size: 12, color: ink(0.92))
            let titleFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
            let room = bounds.width - 44 - 22
            let width = min(
                alert.summary.isEmpty ? room : 200,
                ceil((alert.title as NSString).size(withAttributes: [.font: titleFont]).width) + 1)
            label(alert.title, CGRect(x: 44, y: top, width: width, height: 28), 13, weight: .semibold)
            if !alert.summary.isEmpty && room - width > 24 {
                label(
                    alert.summary, CGRect(x: 44 + width + 8, y: top, width: room - width - 8, height: 28), 12,
                    color: ink(0.62))
            }
        case .inbox(let count):
            label("未读", CGRect(x: 26, y: 20, width: 130, height: 22), 13, weight: .semibold)
            if count > 0 {
                label("\(count) 条", CGRect(x: 58, y: 20, width: 80, height: 22), 11, color: ink(0.58))
            } else {
                label(
                    "没有未读", CGRect(x: 0, y: 80, width: 514, height: 20), 13, color: ink(0.76),
                    weight: .medium, alignment: .center)
            }
        case .pill:
            let start: CGFloat = hardwareWidth > 0 ? 27 : 36
            let end = hardwareWidth > 0 ? 116 - hardwareWidth / 2 : 200
            if end - start >= 12 {
                label(
                    title, CGRect(x: start, y: 0, width: end - start, height: 32), 12, color: ink(0.86),
                    weight: .medium)
            }
        case .music:
            let caption = caption
            label(
                caption.title, CGRect(x: 168, y: titleY, width: titleWidth + 1, height: 24), 18,
                color: caption.placeholder ? ink(0.86) : .white, weight: .semibold)
            if !media.favorites.needsAccess && !media.slots.dual {
                let artist = caption.artist
                let width = min(
                    300,
                    ceil((artist as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width))
                label(artist, CGRect(x: 168, y: titleY + 25, width: width, height: 18), 13, color: ink(0.50))
                if !caption.detail.isEmpty && width < 238 {
                    label(
                        caption.detail, CGRect(x: 168 + width, y: titleY + 25, width: 342 - width, height: 18), 13,
                        color: ink(0.30))
                }
            }
        case .tasks(let count):
            label("Agent 任务", CGRect(x: 26, y: 20, width: 130, height: 22), 13, weight: .semibold)
            let total = " · 共 \(count) 项"
            let width = ceil(
                (total as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width)
            label(
                "\(urgent) 待拍板", CGRect(x: 396 - width, y: 20, width: 100, height: 22), 11,
                color: urgent > 0 ? amber : ink(0.42), alignment: .right)
            label(
                total, CGRect(x: 496 - width, y: 20, width: width, height: 22), 11, color: ink(0.42),
                alignment: .right)
            if count == 0 {
                label(
                    "此刻全部安静", CGRect(x: 0, y: 80, width: 514, height: 20), 13, color: ink(0.76),
                    weight: .medium, alignment: .center)
            }
        }
        if !cover.isHidden && artwork == nil { drawDefaultCover(cover.frame, cover.cornerRadius) }
    }

    /// Quiet dark album card that blends into the black island instead of a bright empty tile.
    private func drawDefaultCover(_ frame: CGRect, _ radius: CGFloat) {
        let shape = NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius)
        let top = NSColor(srgbRed: 0x2A / 255, green: 0x2A / 255, blue: 0x2D / 255, alpha: 1)
        let bottom = NSColor(srgbRed: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255, alpha: 1)
        // Flipped canvas: 90° runs from the top edge down.
        NSGradient(starting: top, ending: bottom)?.draw(in: shape, angle: 90)
        drawSymbol("music.note", center: CGPoint(x: frame.midX, y: frame.midY), size: frame.width * 0.3, color: ink(0.38))
    }

    private func drawUnreadMark() {
        let center = badgeCenter
        drawSymbol("bell", center: center, size: 12, color: ink(0.82))
        let text = unread.count > 99 ? "99+" : "\(unread.count)"
        let font = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .bold)
        let width = max(12, ceil((text as NSString).size(withAttributes: [.font: font]).width) + 6)
        let rect = CGRect(x: center.x + 1, y: center.y - 13, width: width, height: 12)
        // Knock the count out of the bell with a black gap instead of an outline.
        fill(rect.insetBy(dx: -1.5, dy: -1.5), 7.5, .black)
        fill(rect, 6, ink(0.94))
        label(text, rect, 8.5, color: .black, weight: .bold, alignment: .center, digits: true)
    }
}

/// Text for the music page. Blank metadata never leaves an empty title or a dangling "·".
struct Caption: Equatable {
    let title: String
    let artist: String
    let detail: String
    /// No usable song title: show the source as a calm default and hide the spectrum.
    let placeholder: Bool

    init(title: String?, artist: String?, source: String, playing: Bool) {
        let name = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let singer = artist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if name.isEmpty {
            placeholder = true
            self.title = source.isEmpty ? "音乐" : source
            self.artist = playing ? "正在播放" : "暂无播放曲目"
            detail = ""
        } else {
            placeholder = false
            self.title = name
            self.artist = singer
            detail = source.isEmpty ? "" : (singer.isEmpty ? source : " · " + source)
        }
    }
}
