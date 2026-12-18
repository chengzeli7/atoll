import AppKit

@MainActor private final class CountBadge: Canvas {
    var count = 0
    var urgent = false
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        fill(bounds, 9.5, .black)
        let rect = bounds.insetBy(dx: 2, dy: 2)
        fill(rect, 7.5, urgent ? amber : NSColor(white: 0.36, alpha: 1))
        label(
            count > 99 ? "99+" : "\(count)", rect, 10,
            color: urgent ? NSColor(srgbRed: 0.14, green: 0.086, blue: 0, alpha: 1) : .white,
            weight: .bold, alignment: .center, digits: true)
    }
}

@MainActor final class PageSwitch: Canvas {
    let musicButton: Control
    let tasksButton: Control
    let settingsButton: Control
    private let badge = CountBadge(frame: .zero)
    private let thumb = CALayer()
    let meter = Spectrum()

    init(settings: @escaping () -> Void, select: @escaping (Bool) -> Void) {
        musicButton = Control(CGRect(x: 11, y: 46, width: 36, height: 36), "音乐", hover: 0.06) { select(true) }
        tasksButton = Control(CGRect(x: 11, y: 88, width: 36, height: 36), "任务", hover: 0.06) { select(false) }
        settingsButton = Control(CGRect(x: 13, y: 127, width: 32, height: 30), "设置", hover: 0.08, action: settings)
        super.init(frame: CGRect(x: 514, y: 0, width: 58, height: 172))
        wantsLayer = true
        thumb.frame = musicButton.frame
        thumb.backgroundColor = ink(0.1).cgColor
        thumb.cornerRadius = 11
        layer?.addSublayer(thumb)
        for button in [musicButton, tasksButton, settingsButton] {
            button.layer?.cornerRadius = 11
            addSubview(button)
        }
        layer?.addSublayer(meter)
        addSubview(badge)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        fill(CGRect(x: 0, y: 26, width: 0.5, height: 120), 0, ink(0.1))
    }

    enum Tab {
        case music, tasks, settings

        var next: Tab {
            switch self {
            case .music: .tasks
            case .tasks: .settings
            case .settings: .music
            }
        }

        var previous: Tab { next.next }
    }
    private(set) var selected: Tab?
    static let switchDuration = 0.26

    func hide() {
        selected = nil
        thumb.removeAllAnimations()
        meter.stop()
        isHidden = true
    }

    func frame(of tab: Tab) -> CGRect {
        switch tab {
        case .music: musicButton.frame
        case .tasks: tasksButton.frame
        case .settings: settingsButton.frame
        }
    }

    var thumbFrame: CGRect { thumb.frame }
    var thumbVisible: Bool { !thumb.isHidden }

    /// `tab == nil` keeps the rail visible without a selection, e.g. on the unread page.
    func show(tab: Tab?, available: Bool, playing: Bool, color: CGColor, urgent: Int, count: Int) {
        isHidden = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let music = tab == .music
        let settings = tab == .settings
        thumb.isHidden = tab == nil
        settingsButton.icon("gearshape", size: 13, color: ink(settings ? 0.94 : 0.4))
        settingsButton.setAccessibilitySelected(settings)
        if let tab, tab != selected {
            let destination = frame(of: tab)
            if selected != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let current = thumb.presentation() ?? thumb
                let position = CABasicAnimation(keyPath: "position")
                position.fromValue = NSValue(point: current.position)
                position.toValue = NSValue(point: CGPoint(x: destination.midX, y: destination.midY))
                let bounds = CABasicAnimation(keyPath: "bounds")
                bounds.fromValue = NSValue(rect: current.bounds)
                bounds.toValue = NSValue(rect: CGRect(origin: .zero, size: destination.size))
                let move = CAAnimationGroup()
                move.animations = [position, bounds]
                move.duration = Self.switchDuration
                move.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 1.1, 0.4, 1)
                thumb.add(move, forKey: "switch")
            } else {
                thumb.removeAnimation(forKey: "switch")
            }
            thumb.frame = destination
            selected = tab
        }
        musicButton.isEnabled = available
        if !music && available {
            musicButton.image = nil
            meter.show(at: CGPoint(x: 29, y: 64), playing: playing, color: color, mini: true)
        } else {
            meter.stop()
            musicButton.icon("music.note", size: 15, color: ink(music ? 1 : 0.38))
        }
        tasksButton.icon("text.alignleft", size: 14, color: ink(tab == .tasks ? 1 : 0.38))
        musicButton.setAccessibilitySelected(music)
        tasksButton.setAccessibilitySelected(tab == .tasks)
        badge.isHidden = !music || count == 0
        badge.urgent = urgent > 0
        badge.count = urgent > 0 ? urgent : count
        let width: CGFloat = badge.count < 10 ? 19 : badge.count < 100 ? 25 : 31
        badge.frame = CGRect(x: 48 - width, y: 88, width: width, height: 19)
        badge.needsDisplay = true
        tasksButton.setAccessibilityLabel("任务，共 \(count) 项，\(urgent) 待拍板")
    }
}
