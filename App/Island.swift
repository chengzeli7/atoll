import AppKit
import AtollCore

@MainActor final class Island: Canvas {
    let media: Media
    let scrubber: Scrubber
    let scroll = TaskScroll(frame: .zero)
    let cover = CALayer()
    let wave = Spectrum()
    var switchPage: (Bool) -> Void = { _ in }
    var open: () -> Void = {}
    var leave: () -> Void = {}
    var surface = Surface.idle
    var tasks = TodoList()
    var hardwareWidth: CGFloat = 0
    var safeTop: CGFloat = 0
    private var urgent: Int { tasks.visible.filter { $0.bucket == .needsYou }.count }
    private var playing: Bool { media.track?.playing == true }

    private lazy var heart = Control(CGRect(x: 21, y: 98, width: 30, height: 30), "喜欢") { [weak self] in
        self?.media.send(106)
    }
    private lazy var previous = Control(CGRect(x: 171, y: 98, width: 30, height: 30), "上一首") { [weak self] in
        self?.media.send(5)
    }
    private lazy var play = Control(CGRect(x: 217, y: 96, width: 34, height: 34), "播放", rest: 0.1, hover: 0.18) {
        [weak self] in
        guard let self else { return }
        self.media.send(self.media.track?.supports(2) == true ? 2 : self.playing ? 1 : 0)
    }
    private lazy var next = Control(CGRect(x: 267, y: 98, width: 30, height: 30), "下一首") { [weak self] in
        self?.media.send(4)
    }
    private lazy var counter = Control(
        CGRect(x: 396, y: 100, width: 50, height: 26), "查看任务", rest: 0.075, hover: 0.15
    ) { [weak self] in
        self?.switchPage(false)
    }
    private lazy var mini = Control(
        CGRect(x: 298, y: 17, width: 142, height: 24), "返回音乐", rest: 0.065, hover: 0.14
    ) { [weak self] in
        self?.switchPage(true)
    }
    private lazy var pager = Control(.zero, "切换页面", hover: 0) { [weak self] in
        self?.switchPage(self?.surface != .music)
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
        layer?.addSublayer(cover)
        layer?.addSublayer(wave)
    }
    private var mounted = false
    private func mountControls() {
        mounted = true
        for view in [heart, previous, play, next, counter, mini, pager] {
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

    private func updateControls(_ page: Surface, music: Bool, capsule: Bool) {
        for view in [heart, previous, play, next, counter] { view.isHidden = !music }
        play.icon(playing ? "pause.fill" : "play.fill", size: 14)
        play.toolTip = playing ? "暂停" : "播放"
        play.setAccessibilityLabel(play.toolTip)
        play.isEnabled = media.track?.supports(2) == true || media.track?.supports(playing ? 1 : 0) == true
        previous.isEnabled = media.track?.supports(5) == true
        next.isEnabled = media.track?.supports(4) == true
        heart.isEnabled = media.track?.supports(106) == true
        heart.toolTip = heart.isEnabled ? "喜欢" : "当前播放器不支持喜欢"
        let liked = media.track?.isLiked == true
        heart.icon(liked ? "heart.fill" : "heart", size: 13, color: liked ? .systemPink : ink(0.58))
        mini.isHidden = !capsule
        if capsule {
            let minX = max(298, 238 + hardwareWidth / 2)
            mini.frame = CGRect(x: minX, y: 17, width: max(0, 440 - minX), height: 24)
        }
        pager.isHidden = !page.expanded || media.track == nil
        pager.frame = CGRect(x: 194, y: bounds.height - 22, width: 80, height: 22)
    }

    func refresh(_ page: Surface) {
        let music = page == .music
        let list = page.expanded && !music
        let capsule = list && playing
        let changedPage = page.expanded && (surface.expanded != page.expanded || (surface == .music) != music)
        surface = page
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if page.expanded && !mounted { mountControls() }
        if mounted { updateControls(page, music: music, capsule: capsule) }
        scrubber.isHidden = !music
        scrubber.refresh(active: music)
        scroll.isHidden = !list || tasks.visible.isEmpty
        if !scroll.isHidden {
            scroll.rows.needsDisplay = true
            scroll.frame = CGRect(x: 22, y: 50, width: 424, height: bounds.height - 70)
            if scroll.rows.items != tasks.visible { scroll.rows.items = tasks.visible }
            scroll.updateFade()
        }
        let visible = music || page == .pill || capsule
        cover.isHidden = !visible
        wave.isHidden = !visible
        if visible {
            let side: CGFloat = music ? 56 : capsule ? 16 : 19
            let origin =
                music
                ? CGPoint(x: 22, y: 17)
                : capsule ? CGPoint(x: mini.frame.minX + 4, y: 21) : CGPoint(x: hardwareWidth > 0 ? 6 : 13, y: 6.5)
            cover.transform = CATransform3DIdentity
            cover.frame = CGRect(origin: origin, size: CGSize(width: side, height: side))
            cover.cornerRadius = music ? 12 : capsule ? 8 : 5
            cover.opacity = playing ? 1 : 0.82
            if music && !playing { cover.setAffineTransform(.init(scaleX: 0.92, y: 0.92)) }
            if let image = media.artwork?.image {
                if (cover.contents as AnyObject?) !== image {
                    let fade = CATransition()
                    fade.duration = 0.24
                    cover.add(fade, forKey: "art")
                    cover.contents = image
                }
            } else {
                cover.contents = nil
            }
            let center = music ? CGPoint(x: 436, y: 39) : capsule ? CGPoint(x: 423, y: 29) : CGPoint(x: 222, y: 16)
            wave.show(at: center, playing: playing, color: media.artwork?.color ?? ink(0.8).cgColor, mini: capsule)
        } else {
            wave.sublayers?.forEach { $0.removeAllAnimations() }
        }
        if changedPage && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let entry = CABasicAnimation(keyPath: "opacity")
            entry.fromValue = 0.25
            entry.toValue = 1
            entry.duration = 0.26
            layer?.add(entry, forKey: "entry")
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
            if let tint = media.artwork?.color, let color = NSColor(cgColor: tint) {
                NSGradient(starting: color.withAlphaComponent(0.25), ending: color.withAlphaComponent(0))?
                    .draw(
                        fromCenter: CGPoint(x: 59, y: 42), radius: 0, toCenter: CGPoint(x: 59, y: 42), radius: 148,
                        options: [])
            }
            let top = max(23, min(35, safeTop + 1))
            label(title, CGRect(x: 93, y: top, width: 318, height: 20), 15, weight: .semibold)
            label(
                media.track?.artist ?? "", CGRect(x: 93, y: top + 21, width: 330, height: 17), 12.5,
                color: ink(0.54))
            for i in 0..<3 {
                fill(CGRect(x: 405, y: 109 + Double(i) * 3.5, width: 10, height: 1.25), 0.6, ink(0.82))
            }
            label(
                "\(tasks.visible.count)", CGRect(x: 417, y: 100, width: 26, height: 26), 11,
                color: urgent > 0 ? amber : ink(0.8), weight: .medium, alignment: .center, digits: true)
        case .tasks(let count):
            label(
                "Agent 任务", CGRect(x: 28, y: 17, width: 72, height: 24), 12.5, color: ink(0.94), weight: .semibold)
            let summary = count == 0 ? "全部安静" : "\(urgent) 待拍 · \(count - urgent) 项"
            label(
                summary, CGRect(x: 104, y: safeTop > 0 ? 32 : 17, width: 156, height: safeTop > 0 ? 16 : 24),
                11, color: ink(0.5), digits: true)
            if playing {
                label(
                    title,
                    CGRect(x: mini.frame.minX + 26, y: 17, width: max(0, mini.frame.width - 58), height: 24), 11,
                    color: ink(0.86), weight: .medium)
            }
            if count == 0 {
                label(
                    "此刻全部安静", CGRect(x: 0, y: 57, width: 468, height: 20), 12.5,
                    color: ink(0.76), weight: .medium, alignment: .center)
                label(
                    "无待拍板与在途任务", CGRect(x: 0, y: 80, width: 468, height: 17), 11,
                    color: ink(0.42), alignment: .center)
            }
        }
        if !cover.isHidden && media.artwork == nil {
            fill(cover.frame, cover.cornerRadius, ink(0.12))
            let symbol = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(paletteColors: [ink(0.56)]))
            symbol?.draw(in: cover.frame.insetBy(dx: cover.frame.width * 0.25, dy: cover.frame.height * 0.25))
        }
        if surface.expanded && !pager.isHidden {
            let music = surface == .music
            fill(
                CGRect(x: 221, y: bounds.height - 10, width: music ? 15 : 5, height: 2.5), 1.25,
                ink(music ? 0.52 : 0.2))
            fill(
                CGRect(x: music ? 242 : 232, y: bounds.height - 10, width: music ? 5 : 15, height: 2.5), 1.25,
                ink(music ? 0.2 : 0.52))
        }
    }
}
