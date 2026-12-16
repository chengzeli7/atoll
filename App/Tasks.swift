import AppKit
import AtollCore

@MainActor final class TaskRows: Canvas {
    var clicked: (Todo) -> Void = { _ in }
    private var pressed: Todo?
    private var hover: Int?
    private var spinners: [Int: CAShapeLayer] = [:]

    func stopActivity() {
        for spinner in spinners.values { spinner.removeFromSuperlayer() }
        spinners.removeAll()
    }

    func syncActivity() {
        let visible = visibleRect
        let start = max(0, Int(visible.minY / 32))
        let end = min(items.count, Int(visible.maxY / 32) + 1)
        let working = Set((start..<max(start, end)).filter { items[$0].bucket == .working })
        for index in Set(spinners.keys).subtracting(working) {
            spinners.removeValue(forKey: index)?.removeFromSuperlayer()
        }
        for index in working where spinners[index] == nil {
            let arc = CAShapeLayer()
            arc.bounds = CGRect(x: 0, y: 0, width: 10, height: 10)
            arc.position = CGPoint(x: 13, y: index * 32 + 16)
            arc.path = CGPath(ellipseIn: arc.bounds.insetBy(dx: 0.75, dy: 0.75), transform: nil)
            arc.strokeColor = ink(0.75).cgColor
            arc.fillColor = nil
            arc.lineWidth = 1.5
            arc.strokeEnd = 0.25
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let rotate = CABasicAnimation(keyPath: "transform.rotation.z")
                rotate.fromValue = 0
                rotate.toValue = Double.pi * 2
                rotate.duration = 1.1
                rotate.repeatCount = .infinity
                arc.add(rotate, forKey: "activity")
            }
            layer?.addSublayer(arc)
            spinners[index] = arc
        }
    }

    var items: [Todo] = [] {
        didSet {
            setFrameSize(CGSize(width: 490, height: CGFloat(items.count * 32 + 18)))
            needsDisplay = true
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [
                    .inVisibleRect, .activeAlways,
                    .mouseEnteredAndExited, .mouseMoved,
                ], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    private func index(_ event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        let index = Int(point.y / 32)
        return visibleRect.contains(point) && items.indices.contains(index) ? index : nil
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { highlight(nil) }
    override func mouseMoved(with event: NSEvent) { highlight(index(event)) }
    private func highlight(_ index: Int?) {
        guard index != hover else { return }
        hover = index
        let transition = CATransition()
        transition.duration = 0.13
        layer?.add(transition, forKey: "hover")
        needsDisplay = true
    }
    override func mouseDown(with event: NSEvent) { pressed = index(event).map { items[$0] } }
    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil }
        guard let pressed, let i = index(event), items[i] == pressed else { return }
        clicked(pressed)
    }

    override func draw(_ dirtyRect: NSRect) {
        let start = max(0, Int(dirtyRect.minY / 32))
        let end = min(items.count, Int(dirtyRect.maxY / 32) + 1)
        guard start < end else { return }
        for i in start..<end {
            let item = items[i]
            let urgent = item.bucket == .needsYou
            let hot = hover == i
            let y = CGFloat(i * 32)
            func box(_ x: CGFloat, _ width: CGFloat) -> CGRect { CGRect(x: x, y: y, width: width, height: 32) }
            if hot { fill(box(0, 490), 9, ink(0.07)) }
            if item.bucket == .working {
                let arc = NSBezierPath()
                arc.appendArc(withCenter: CGPoint(x: 13, y: y + 16), radius: 4.25, startAngle: 0, endAngle: 360)
                arc.lineWidth = 1.5
                ink(0.14).setStroke()
                arc.stroke()
            } else {
                if urgent {
                    fill(CGRect(x: 7, y: y + 10, width: 12, height: 12), 6, amber.withAlphaComponent(0.16))
                }
                let r = urgent ? 3.0 : 2.5
                fill(CGRect(x: 13 - r, y: y + 16 - r, width: 2 * r, height: 2 * r), r, urgent ? amber : ink(0.30))
            }
            var status = item.status ?? item.progress.map { "\(Int($0 * 100))%" } ?? ""
            if let due = item.dueAt, item.imminent(.now) {
                status = due < .now ? "已逾期" : "\(Int(ceil(due.timeIntervalSinceNow / 60))) 分钟"
            }
            let right: CGFloat = 478
            let statusWidth = max(52.0, min(92.0, Double(status.count) * 11.0))
            let sourceWidth = item.source == nil ? 0.0 : 86.0
            label(
                item.title, box(29, right - 51 - statusWidth - sourceWidth), 13,
                color: urgent ? .white : ink(0.86), weight: urgent ? .medium : .regular)
            label(
                item.source ?? "", box(right - 11 - statusWidth - sourceWidth, sourceWidth), 11,
                color: ink(0.30), alignment: .right)
            label(
                status, box(right - statusWidth, statusWidth), 11,
                color: urgent ? amber : ink(0.46), alignment: .right, digits: true)
        }
    }
}

@MainActor final class TaskScroll: NSScrollView {
    let rows = TaskRows(frame: .zero)
    private let fade = CAGradientLayer()
    var hold: (Bool) -> Void = { _ in }
    private var hovering = false
    private var scrolling = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        drawsBackground = false
        hasVerticalScroller = false
        verticalScrollElasticity = .automatic
        documentView = rows
        wantsLayer = true
        rows.wantsLayer = true
        fade.colors = [NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
        contentView.postsBoundsChangedNotifications = true
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(updateFade), name: NSView.boundsDidChangeNotification, object: contentView)
        center.addObserver(
            self, selector: #selector(scrollChanged(_:)), name: NSScrollView.willStartLiveScrollNotification,
            object: self)
        center.addObserver(
            self, selector: #selector(scrollChanged(_:)), name: NSScrollView.didEndLiveScrollNotification,
            object: self)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    override func mouseEntered(with event: NSEvent) {
        hovering = true
        hold(true)
    }
    override func mouseExited(with event: NSEvent) {
        hovering = false
        hold(scrolling)
    }
    @objc private func scrollChanged(_ note: Notification) {
        scrolling = note.name == NSScrollView.willStartLiveScrollNotification
        hold(hovering || scrolling)
    }
    func reset() {
        hovering = false
        scrolling = false
        hold(false)
    }

    @objc func updateFade() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if !isHidden { rows.syncActivity() }
        fade.frame = bounds
        fade.locations = [0, 0.79, 1]
        layer?.mask =
            rows.bounds.height > bounds.height && rows.visibleRect.maxY < rows.bounds.maxY - 1 ? fade : nil
        CATransaction.commit()
    }
}
