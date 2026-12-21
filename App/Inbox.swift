import AppKit
import AtollCore

@MainActor func symbol(for source: String) -> String {
    switch source {
    case "z3": "sparkle"
    case "feishu", "lark": "bubble.left.fill"
    case MemoryAlert.source: "memorychip"
    default: "bell.fill"
    }
}

@MainActor func drawSymbol(_ name: String, center: CGPoint, size: CGFloat, color: NSColor) {
    guard
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .semibold).applying(.init(paletteColors: [color])))
    else { return }
    let rect = CGRect(
        x: center.x - image.size.width / 2, y: center.y - image.size.height / 2,
        width: image.size.width, height: image.size.height)
    image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
}

func relative(_ date: Date?, now: Date = .now) -> String {
    guard let date else { return "" }
    let seconds = max(0, now.timeIntervalSince(date))
    if seconds < 60 { return "刚刚" }
    if seconds < 3600 { return "\(Int(seconds / 60)) 分钟前" }
    if seconds < 86400 { return "\(Int(seconds / 3600)) 小时前" }
    return "\(Int(seconds / 86400)) 天前"
}

/// Unread rows. Opening a row removes it; there is no read state to return to.
@MainActor final class AlertRows: Canvas {
    static let height: CGFloat = 42
    var clicked: (Alert) -> Void = { _ in }
    private var pressed: Alert?
    private var hover: Int?

    var items: [Alert] = [] {
        didSet {
            setFrameSize(CGSize(width: 490, height: CGFloat(items.count) * Self.height + 12))
            if let hover, hover >= items.count { self.hover = nil }
            needsDisplay = true
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited, .mouseMoved],
                owner: self))
    }
    required init?(coder: NSCoder) { nil }

    // Use the text bounds, excluding row padding. Three 42 pt rows share a 124 pt clip.
    func visibleAlerts(in clip: CGRect) -> Set<Alert> {
        let visible = bounds.intersection(clip)
        guard !visible.isEmpty else { return [] }
        let first = max(0, Int(visible.minY / Self.height))
        let end = min(items.count, Int(ceil(visible.maxY / Self.height)))
        guard first < end else { return [] }
        var result = Set<Alert>()
        for i in first..<end {
            let y = CGFloat(i) * Self.height
            let single = items[i].summary.isEmpty
            let text = CGRect(x: 34, y: y + (single ? 12 : 4), width: 444, height: single ? 18 : 33)
            if visible.contains(text) { result.insert(items[i]) }
        }
        return result
    }

    func index(at point: CGPoint) -> Int? {
        let index = Int(point.y / Self.height)
        return point.y >= 0 && items.indices.contains(index) ? index : nil
    }
    private func index(_ event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        return visibleRect.contains(point) ? index(at: point) : nil
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { highlight(nil) }
    override func mouseMoved(with event: NSEvent) { highlight(index(event)) }
    private func highlight(_ index: Int?) {
        guard index != hover else { return }
        hover = index
        let transition = CATransition()
        transition.duration = 0.12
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
        let now = Date.now
        for (i, item) in items.enumerated() {
            let y = CGFloat(i) * Self.height
            guard dirtyRect.intersects(CGRect(x: 0, y: y, width: 490, height: Self.height)) else { continue }
            if hover == i { fill(CGRect(x: 0, y: y, width: 490, height: Self.height), 10, ink(0.07)) }
            drawSymbol(symbol(for: item.source), center: CGPoint(x: 15, y: y + 21), size: 11, color: ink(0.7))
            let time = relative(item.createdAt, now: now)
            let trailing: CGFloat = item.url == nil ? 12 : 30
            let timeWidth =
                time.isEmpty
                ? 0 : ceil((time as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width)
            let line: CGFloat = item.summary.isEmpty ? y + 12 : y + 4
            label(
                item.title, CGRect(x: 34, y: line, width: 456 - trailing - timeWidth - 10, height: 18), 13,
                color: ink(0.94), weight: .medium)
            if !item.summary.isEmpty {
                label(
                    item.summary, CGRect(x: 34, y: y + 21, width: 456 - trailing, height: 16), 11.5,
                    color: ink(0.5))
            }
            if !time.isEmpty {
                label(
                    time, CGRect(x: 490 - trailing - timeWidth, y: line, width: timeWidth, height: 18), 11,
                    color: ink(0.34), alignment: .right)
            }
            if item.url != nil {
                drawSymbol(
                    "arrow.up.right", center: CGPoint(x: 476, y: line + 9), size: 9,
                    color: ink(hover == i ? 0.8 : 0.36))
            }
        }
    }
}

@MainActor final class AlertScroll: NSScrollView {
    let rows = AlertRows(frame: .zero)
    var viewportChanged: () -> Void = {}

    @objc private func clipMoved() { viewportChanged() }

    override init(frame: NSRect) {
        super.init(frame: frame)
        drawsBackground = false
        hasVerticalScroller = false
        verticalScrollElasticity = .automatic
        documentView = rows
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(clipMoved), name: NSView.boundsDidChangeNotification, object: contentView)
    }
    required init?(coder: NSCoder) { nil }
}
