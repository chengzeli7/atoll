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
    private var selected: Bool?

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

    func hide() {
        selected = nil
        meter.stop()
        isHidden = true
    }

    func show(music: Bool, settings: Bool, available: Bool, playing: Bool, color: CGColor, urgent: Int, count: Int)
    {
        isHidden = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        thumb.isHidden = settings
        settingsButton.icon("gearshape", size: 13, color: ink(settings ? 0.94 : 0.4))
        settingsButton.layer?.backgroundColor = ink(settings ? 0.1 : 0).cgColor
        settingsButton.setAccessibilitySelected(settings)
        if music != selected {
            let destination = music ? musicButton.frame : tasksButton.frame
            if selected != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let move = CABasicAnimation(keyPath: "position.y")
                move.fromValue = thumb.presentation()?.position.y ?? thumb.position.y
                move.toValue = destination.midY
                move.duration = 0.56
                move.timingFunction = CAMediaTimingFunction(controlPoints: 0.34, 1.22, 0.44, 1)
                thumb.add(move, forKey: "switch")
            }
            thumb.frame = destination
            selected = music
        }
        musicButton.isEnabled = available
        if !music && available {
            musicButton.image = nil
            meter.show(at: CGPoint(x: 29, y: 64), playing: playing, color: color, mini: true)
        } else {
            meter.stop()
            musicButton.icon("music.note", size: 15, color: ink(music ? 1 : 0.38))
        }
        tasksButton.icon("text.alignleft", size: 14, color: ink(music || settings ? 0.38 : 1))
        musicButton.setAccessibilitySelected(music)
        tasksButton.setAccessibilitySelected(!music && !settings)
        badge.isHidden = !music || count == 0
        badge.urgent = urgent > 0
        badge.count = urgent > 0 ? urgent : count
        let width: CGFloat = badge.count < 10 ? 19 : badge.count < 100 ? 25 : 31
        badge.frame = CGRect(x: 48 - width, y: 88, width: width, height: 19)
        badge.needsDisplay = true
        tasksButton.setAccessibilityLabel("任务，共 \(count) 项，\(urgent) 待拍板")
    }
}
