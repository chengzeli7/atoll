import AppKit
import AtollCore

@MainActor final class TaskRows: Canvas {
    var clicked: (Todo) -> Void = { _ in }
    private var pressed: Todo?
    private var hover: Int?
    var items: [Todo] = [] {
        didSet {
            setFrameSize(CGSize(width: 424, height: CGFloat(items.count * 34 + (items.count > 4 ? 12 : 0))))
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
        let index = Int(point.y / 34)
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
        let start = max(0, Int(dirtyRect.minY / 34))
        let end = min(items.count, Int(dirtyRect.maxY / 34) + 1)
        guard start < end else { return }
        for i in start..<end {
            let item = items[i]
            let urgent = item.bucket == .needsYou
            let hot = hover == i
            let y = CGFloat(i * 34)
            func box(_ x: CGFloat, _ width: CGFloat) -> CGRect { CGRect(x: x, y: y, width: width, height: 32) }
            if urgent || hot {
                fill(box(0, 424), 8, urgent ? amber.withAlphaComponent(hot ? 0.15 : 0.085) : ink(0.075))
            }
            if item.bucket == .working {
                let arc = NSBezierPath()
                arc.appendArc(withCenter: CGPoint(x: 14, y: y + 16), radius: 4.3, startAngle: -60, endAngle: 205)
                arc.lineWidth = 1.5
                arc.lineCapStyle = .round
                ink(0.64).setStroke()
                arc.stroke()
            } else {
                let r = urgent ? 3.25 : 2.75
                fill(CGRect(x: 14 - r, y: y + 16 - r, width: 2 * r, height: 2 * r), r, urgent ? amber : ink(0.34))
            }
            var status = item.status ?? item.progress.map { "\(Int($0 * 100))%" } ?? ""
            if let due = item.dueAt, item.imminent(.now) {
                status = due < .now ? "已逾期" : "\(Int(ceil(due.timeIntervalSinceNow / 60))) 分钟"
            }
            let right: CGFloat = hot ? 396 : 414
            let statusWidth = status.isEmpty ? 0.0 : min(82.0, 12.0 + Double(status.count) * 10)
            let sourceWidth = item.source == nil ? 0.0 : 74.0
            label(
                item.title, box(28, right - 34 - statusWidth - sourceWidth), 12.5, color: ink(0.9), weight: .medium
            )
            label(
                item.source ?? "", box(right - statusWidth - sourceWidth, sourceWidth), 10.5,
                color: ink(0.38), alignment: .right)
            label(
                status, box(right - statusWidth, statusWidth), 11,
                color: urgent ? amber : ink(0.52), alignment: .right, digits: true)
            if hot, item.action?.destination != nil {
                let arrow = NSBezierPath()
                arrow.move(to: CGPoint(x: 407, y: y + 13))
                arrow.line(to: CGPoint(x: 410, y: y + 16))
                arrow.line(to: CGPoint(x: 407, y: y + 19))
                arrow.lineWidth = 1.4
                ink(0.6).setStroke()
                arrow.stroke()
            }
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
        fade.frame = bounds
        fade.locations = [0, 0.84, 1]
        layer?.mask = rows.items.count > 4 && rows.visibleRect.maxY < rows.bounds.maxY - 1 ? fade : nil
        CATransaction.commit()
    }
}
