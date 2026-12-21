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
    let inboxButton: Control
    let settingsButton: Control
    let unreadDot = CALayer()
    private let badge = CountBadge(frame: .zero)
    private let thumb = CALayer()
    let meter = Spectrum()

    init(select: @escaping (Tab) -> Void) {
        func button(_ tab: Tab, _ title: String) -> Control {
            let rect = CGRect(x: 13, y: 16 + 36 * tab.rawValue, width: 32, height: 32)
            return Control(rect, title, hover: 0.08) { select(tab) }
        }
        musicButton = button(.music, "音乐")
        tasksButton = button(.tasks, "任务")
        inboxButton = button(.inbox, "未读通知")
        settingsButton = button(.settings, "设置")
        super.init(frame: CGRect(x: 514, y: 0, width: 58, height: 172))
        wantsLayer = true
        thumb.frame = musicButton.frame
        thumb.backgroundColor = ink(0.1).cgColor
        thumb.cornerRadius = 11
        layer?.addSublayer(thumb)
        for button in [musicButton, tasksButton, inboxButton, settingsButton] {
            button.layer?.cornerRadius = 11
            addSubview(button)
        }
        layer?.addSublayer(meter)
        addSubview(badge)
        unreadDot.frame = CGRect(x: inboxButton.frame.midX + 6, y: inboxButton.frame.midY - 11, width: 6, height: 6)
        unreadDot.cornerRadius = 3
        unreadDot.backgroundColor = amber.cgColor
        unreadDot.isHidden = true
        layer?.addSublayer(unreadDot)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        fill(CGRect(x: 0, y: 18, width: 0.5, height: 136), 0, ink(0.1))
    }

    enum Tab: Int, CaseIterable {
        case music, tasks, inbox, settings

        var next: Tab { Self.allCases[(rawValue + 1) % Self.allCases.count] }
        var previous: Tab { Self.allCases[(rawValue + Self.allCases.count - 1) % Self.allCases.count] }
        var hasList: Bool { self == .tasks || self == .inbox }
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
        case .inbox: inboxButton.frame
        case .settings: settingsButton.frame
        }
    }

    var thumbFrame: CGRect { thumb.frame }

    func show(tab: Tab, available: Bool, playing: Bool, color: CGColor, urgent: Int, count: Int, unread: Int) {
        isHidden = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let music = tab == .music
        let settings = tab == .settings
        inboxButton.icon("bell", size: 14, color: ink(tab == .inbox ? 1 : 0.4))
        inboxButton.setAccessibilitySelected(tab == .inbox)
        inboxButton.setAccessibilityLabel(unread > 0 ? "未读通知，\(unread) 条" : "未读通知")
        unreadDot.isHidden = unread == 0
        settingsButton.icon("gearshape", size: 13, color: ink(settings ? 0.94 : 0.4))
        settingsButton.setAccessibilitySelected(settings)
        if tab != selected {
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
        }
        selected = tab
        musicButton.isEnabled = available
        if !music && available {
            musicButton.image = nil
            let center = CGPoint(x: musicButton.frame.midX, y: musicButton.frame.midY)
            meter.show(at: center, playing: playing, color: color, mini: true)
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
        badge.frame = CGRect(
            x: tasksButton.frame.maxX + 3 - width, y: tasksButton.frame.minY - 2, width: width, height: 19)
        badge.needsDisplay = true
        tasksButton.setAccessibilityLabel("任务，共 \(count) 项，\(urgent) 待拍板")
    }
}
