import AppKit
import AtollCore

@MainActor final class Island: Canvas {
    let media: Media
    let scrubber: Scrubber
    let scroll = TaskScroll(frame: .zero)
    let cover = CALayer()
    private let glow = CALayer()
    private(set) lazy var pages = PageSwitch { [weak self] music in self?.switchPage(music) }
    let wave = Spectrum()
    var switchPage: (Bool) -> Void = { _ in }
    var open: () -> Void = {}
    var repairAccess: () -> Void = {}
    private lazy var accessButton: Control = {
        let button = Control(CGRect(x: 331, y: 10, width: 117, height: 26), "设置辅助功能", rest: 0.08) { [weak self] in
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

    private lazy var heart = Control(CGRect(x: 418, y: 113, width: 30, height: 30), "喜欢") { [weak self] in
        self?.media.toggleFavorite()
    }
    private lazy var previous = Control(CGRect(x: 218, y: 113, width: 30, height: 30), "上一首") { [weak self] in
        self?.media.send(5)
    }
    private lazy var play = Control(CGRect(x: 270, y: 113, width: 34, height: 30), "播放", rest: 0, hover: 0.11) {
        [weak self] in
        guard let self else { return }
        self.media.send(self.media.track?.supports(2) == true ? 2 : self.playing ? 1 : 0)
    }
    private lazy var next = Control(CGRect(x: 326, y: 113, width: 30, height: 30), "下一首") { [weak self] in
        self?.media.send(4)
    }
    init(_ media: Media) {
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
        addSubview(scrubber)
        addSubview(scroll)
        glow.frame = CGRect(x: 24, y: 57, width: 80, height: 80)
        glow.cornerRadius = 15
        glow.shadowRadius = 13
        glow.shadowOffset = .zero
        glow.shadowPath = CGPath(roundedRect: glow.bounds, cornerWidth: 15, cornerHeight: 15, transform: nil)
        layer?.addSublayer(glow)
        layer?.addSublayer(cover)
        layer?.addSublayer(wave)
    }
    private var mounted = false
    private func mountControls() {
        mounted = true
        addSubview(pages)
        addSubview(accessButton)
        for view in [heart, previous, play, next] {
            addSubview(view)
        }
        previous.icon("backward.end.fill", color: ink(0.8))
        next.icon("forward.end.fill", color: ink(0.8))
    }
    required init?(coder: NSCoder) { nil }
    override func mouseDown(with event: NSEvent) { if !surface.expanded { open() } }
    override func mouseEntered(with event: NSEvent) { open() }
    override func mouseExited(with event: NSEvent) { leave() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .enabledDuringMouseDrag],
                owner: self))
    }

    private func updateControls(_ page: Surface, music: Bool) {
        for view in [heart, previous, play, next] { view.isHidden = !music }
        play.icon(playing ? "pause.fill" : "play.fill", size: 16)
        play.toolTip = playing ? "暂停" : "播放"
        play.setAccessibilityLabel(play.toolTip)
        play.isEnabled = media.track?.supports(2) == true || media.track?.supports(playing ? 1 : 0) == true
        previous.isEnabled = media.track?.supports(5) == true
        next.isEnabled = media.track?.supports(4) == true
        pages.isHidden = !page.expanded
        if page.expanded { pages.show(music: music, available: media.track != nil, urgent: urgent > 0) }
        let supported =
            media.track?.bundleIdentifier == NetEaseMenu.bundleID
            || media.track?.bundleIdentifier == "com.apple.Music" || media.track?.supports(106) == true
        accessButton.isHidden = !music || !media.favorites.needsAccess
        heart.isHidden = !music || !supported
        heart.isEnabled = !media.favorites.busy
        let liked = media.favorites.liked ?? media.track?.isLiked ?? false
        heart.toolTip = media.favorites.message ?? (liked ? "取消喜欢" : "喜欢歌曲")
        heart.setAccessibilityLabel(heart.toolTip)
        heart.icon(liked ? "heart.fill" : "heart", size: 14, color: liked ? .systemPink : ink(0.68))
    }

    func refresh(_ page: Surface) {
        let music = page == .music
        let list = page.expanded && !music
        let changedPage = page.expanded && (surface.expanded != page.expanded || (surface == .music) != music)
        surface = page
        if page.expanded && !mounted { mountControls() }
        if mounted { updateControls(page, music: music) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        scrubber.isHidden = !music
        scrubber.refresh(active: music)
        scroll.isHidden = !list || tasks.visible.isEmpty
        if !scroll.isHidden {
            scroll.rows.needsDisplay = true
            scroll.frame = CGRect(x: 22, y: 48, width: 424, height: bounds.height - 64)
            if scroll.rows.items != tasks.visible { scroll.rows.items = tasks.visible }
            scroll.updateFade()
        }
        let visible = music || page == .pill
        cover.isHidden = !visible
        wave.isHidden = !visible
        glow.isHidden = !music || media.artwork == nil
        if visible {
            let side: CGFloat = music ? 88 : 19
            let origin = music ? CGPoint(x: 20, y: 53) : CGPoint(x: hardwareWidth > 0 ? 6 : 13, y: 6.5)
            cover.transform = CATransform3DIdentity
            cover.frame = CGRect(origin: origin, size: CGSize(width: side, height: side))
            cover.cornerRadius = music ? 15 : 5
            cover.opacity = playing ? 1 : 0.78
            glow.shadowColor = media.artwork?.color
            glow.shadowOpacity = playing ? 0.32 : 0.10
            let image = media.artwork?.image
            if (cover.contents as AnyObject?) !== image {
                let fade = CATransition()
                fade.duration = 0.24
                cover.add(fade, forKey: "art")
                cover.contents = image
            }
            let center = music ? CGPoint(x: 439, y: 64) : CGPoint(x: 222, y: 16)
            wave.show(at: center, playing: playing, color: media.artwork?.color ?? ink(0.8).cgColor, mini: false)
        } else {
            wave.sublayers?.forEach { $0.removeAllAnimations() }
        }
        if changedPage && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let entry = CABasicAnimation(keyPath: "opacity")
            entry.fromValue = 0.25
            entry.toValue = 1
            entry.duration = 0.26
            (music ? scrubber.layer : scroll.layer)?.add(entry, forKey: "entry")
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let title = media.track?.title ?? ""
        switch surface {
        case .idle: return
        case .pill:
            let start: CGFloat = hardwareWidth > 0 ? 29 : 40
            let end = hardwareWidth > 0 ? 120 - hardwareWidth / 2 : 202
            if end - start >= 12 {
                label(
                    title, CGRect(x: start, y: 0, width: end - start, height: 32), 12, color: ink(0.9),
                    weight: .medium)
            }
        case .music:
            label(title, CGRect(x: 126, y: 52, width: 294, height: 20), 15, weight: .semibold)
            label(media.track?.artist ?? "", CGRect(x: 126, y: 72, width: 322, height: 16), 12.5, color: ink(0.58))
        case .tasks(let count):
            let summary = count == 0 ? "全部安静" : "\(urgent) 待拍 · \(count) 项"
            label(
                summary, CGRect(x: 322, y: 10, width: 126, height: 26), 11,
                color: ink(0.48), alignment: .right, digits: true)
            if count == 0 {
                label(
                    "此刻全部安静", CGRect(x: 0, y: 68, width: 468, height: 20), 12.5,
                    color: ink(0.76), weight: .medium, alignment: .center)
                label(
                    "无待拍板与在途任务", CGRect(x: 0, y: 91, width: 468, height: 17), 11,
                    color: ink(0.42), alignment: .center)
            }
        }
        if !cover.isHidden && media.artwork == nil {
            fill(cover.frame, cover.cornerRadius, ink(0.12))
            let symbol = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(paletteColors: [ink(0.56)]))
            symbol?.draw(in: cover.frame.insetBy(dx: cover.frame.width * 0.25, dy: cover.frame.height * 0.25))
        }
    }
}
