import AppKit
import AtollCore

let amber = NSColor(srgbRed: 245 / 255, green: 179 / 255, blue: 61 / 255, alpha: 1)

@MainActor func ink(_ alpha: CGFloat) -> NSColor { .white.withAlphaComponent(alpha) }

/// The exact fonts and text widths used when drawing island labels.
@MainActor enum Typeface {
    static func font(_ size: CGFloat, weight: NSFont.Weight = .regular, digits: Bool = false) -> NSFont {
        digits
            ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
            : NSFont.systemFont(ofSize: size, weight: weight)
    }

    static func width(_ text: String, font: NSFont) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    static let taskStatus = font(TaskRowLayout.detailFontSize, digits: true)
    static let taskSource = font(TaskRowLayout.detailFontSize)
}

@MainActor class Canvas: NSView {
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func label(
        _ text: String, _ box: CGRect, _ size: CGFloat, color: NSColor = .white,
        weight: NSFont.Weight = .regular, alignment: NSTextAlignment = .left, digits: Bool = false
    ) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = alignment
        let font = Typeface.font(size, weight: weight, digits: digits)
        let height = ceil(font.ascender - font.descender + font.leading)
        let rect = CGRect(x: box.minX, y: box.midY - height / 2, width: box.width, height: height)
        text.draw(in: rect, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }

    func fill(_ rect: CGRect, _ radius: CGFloat, _ color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    }
}

@MainActor final class Control: NSButton {
    var invoke: () -> Void = {}
    private let resting: CGFloat
    private let hovered: CGFloat

    init(
        _ frame: CGRect, _ title: String, rest: CGFloat = 0, hover: CGFloat = 0.1,
        action: @escaping () -> Void
    ) {
        resting = rest
        hovered = hover
        super.init(frame: frame)
        invoke = action
        isBordered = false
        self.title = ""
        toolTip = title
        setAccessibilityLabel(title)
        imagePosition = .imageOnly
        wantsLayer = true
        layer?.cornerRadius = frame.height / 2
        layer?.backgroundColor = ink(rest).cgColor
        target = self
        self.action = #selector(trigger)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
                owner: self))
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    @objc private func trigger() { invoke() }
    override func mouseEntered(with event: NSEvent) { if isEnabled { highlightBackground(hovered) } }
    override func mouseExited(with event: NSEvent) { highlightBackground(resting) }
    private func highlightBackground(_ alpha: CGFloat) {
        layer?.backgroundColor = ink(alpha).cgColor
    }
    func icon(_ symbol: String, size: CGFloat = 12, color: NSColor = .white) {
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .medium))
        contentTintColor = color
    }
}

@MainActor final class Spectrum: CALayer {
    private let beats: [([Double], [NSNumber], Double, Double)] = [
        ([0.3, 0.75, 0.45], [0, 0.5, 1], 2.1, 0),
        ([0.85, 0.35, 1], [0, 0.6, 1], 1.7, 0.6),
        ([0.5, 0.95, 0.3], [0, 0.4, 1], 2.5, 1.1),
        ([0.25, 0.65, 0.4], [0, 0.55, 1], 1.9, 0.3),
    ]
    func stop() {
        isHidden = true
        sublayers?.forEach { $0.removeAnimation(forKey: "breath") }
    }
    func show(at center: CGPoint, playing: Bool, color: CGColor, mini: Bool) {
        isHidden = false
        position = center
        bounds = CGRect(x: 0, y: 0, width: mini ? 10 : 14, height: 12)
        for (i, beat) in beats.prefix(mini ? 3 : 4).enumerated() {
            let bar: CALayer
            if let layers = sublayers, i < layers.count {
                bar = layers[i]
            } else {
                bar = CALayer()
                addSublayer(bar)
            }
            bar.anchorPoint = CGPoint(x: 0.5, y: 1)
            bar.bounds = CGRect(x: 0, y: 0, width: 2, height: 12)
            bar.position = CGPoint(x: 1 + 4 * i, y: 12)
            bar.cornerRadius = 1
            bar.backgroundColor = color
            bar.opacity = playing ? 0.9 : 0.45
            bar.transform = CATransform3DMakeScale(1, playing ? beat.0[0] : 0.2, 1)
            if !playing || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                bar.removeAnimation(forKey: "breath")
            } else if bar.animation(forKey: "breath") == nil {
                let animation = CAKeyframeAnimation(keyPath: "transform.scale.y")
                animation.values = beat.0
                animation.keyTimes = beat.1
                animation.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 2)
                animation.duration = beat.2
                animation.beginTime = CACurrentMediaTime() - beat.3
                animation.autoreverses = true
                animation.repeatCount = .infinity
                bar.add(animation, forKey: "breath")
            }
        }
    }
}

@MainActor final class Scrubber: Canvas {
    let media: Media
    private var railBounds: CGRect { bounds.insetBy(dx: 46, dy: 0) }
    private var hovering = false
    private var fraction: Double?
    private var timer: Timer?
    var dragging: Bool { identity != nil }
    var ticking: Bool { timer?.isValid == true }
    private var identity: [String?]?
    init(_ media: Media) {
        self.media = media
        super.init(frame: CGRect(x: 168, y: 82, width: 342, height: 16))
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
                owner: self))
    }
    required init?(coder: NSCoder) { nil }
    func refresh(active: Bool) {
        if !active || media.track?.identity != identity {
            fraction = nil
            identity = nil
        }
        if active && media.clock.rate > 0 {
            if timer == nil {
                let tick = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.needsDisplay = true }
                }
                RunLoop.main.add(tick, forMode: .common)
                timer = tick
            }
        } else {
            timer?.invalidate()
            timer = nil
        }
        needsDisplay = true
    }
    override func mouseEntered(with event: NSEvent) {
        hovering = true
        needsDisplay = true
    }
    override func mouseExited(with event: NSEvent) {
        hovering = false
        needsDisplay = true
    }
    override func mouseDown(with event: NSEvent) {
        guard media.canSend, media.track?.supports(24) == true,
            railBounds.contains(convert(event.locationInWindow, from: nil))
        else { return }
        identity = media.track?.identity
        mouseDragged(with: event)
    }
    override func mouseDragged(with event: NSEvent) {
        guard identity != nil, identity == media.track?.identity else { return }
        fraction = min(
            1, max(0, (convert(event.locationInWindow, from: nil).x - railBounds.minX) / railBounds.width))
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        if let fraction, media.track?.identity == identity { media.seek(fraction) }
        identity = nil
        fraction = nil
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        let total = media.clock.duration
        let elapsed = fraction.map { total * $0 } ?? media.clock.elapsed()
        func time(_ t: Double) -> String {
            guard total > 0, t.isFinite, t < 1e9 else { return "–:––" }
            return String(format: "%d:%02d", Int(t.rounded()) / 60, Int(t.rounded()) % 60)
        }
        label(
            time(elapsed), CGRect(x: 0, y: 0, width: 42, height: 16), 11,
            color: ink(dragging ? 1 : 0.42), digits: true)
        label(
            "−" + time(total - elapsed), CGRect(x: bounds.width - 42, y: 0, width: 42, height: 16), 11,
            color: ink(0.42), alignment: .right, digits: true)
        let hot = (hovering || dragging) && media.canSend && media.track?.supports(24) == true
        var rail = railBounds.insetBy(dx: 0, dy: hot ? 5 : 6)
        fill(rail, rail.height / 2, ink(0.14))
        rail.size.width *= total > 0 ? elapsed / total : 0
        fill(rail, rail.height / 2, ink(0.92))
        if hot { fill(CGRect(x: rail.maxX - 6, y: 2, width: 12, height: 12), 6, .white) }
    }
}
