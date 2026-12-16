import AppKit
import AtollCore

let amber = NSColor(srgbRed: 0.96, green: 0.73, blue: 0.32, alpha: 1)

@MainActor func ink(_ alpha: CGFloat) -> NSColor { .white.withAlphaComponent(alpha) }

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
        let font =
            digits
            ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
            : NSFont.systemFont(ofSize: size, weight: weight)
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
        ([2.5, 7, 4, 8.5, 2.5], [0, 0.3, 0.65, 0.82, 1], 1.48, 0),
        ([9, 3, 7.5, 9], [0, 0.35, 0.7, 1], 1.24, 0.18),
        ([4.5, 9.5, 2.5, 6.5, 4.5], [0, 0.25, 0.55, 0.8, 1], 1.76, 0.36),
        ([7, 10, 3, 7], [0, 0.4, 0.72, 1], 1.36, 0.09),
        ([3, 8.5, 4.5, 9, 3], [0, 0.32, 0.62, 0.85, 1], 1.62, 0.48),
        ([6, 2.5, 8, 6], [0, 0.45, 0.78, 1], 1.32, 0.27),
    ]
    func show(at center: CGPoint, playing: Bool, color: CGColor, mini: Bool) {
        position = center
        bounds = CGRect(x: 0, y: 0, width: 18, height: 12)
        for (i, beat) in beats.enumerated() {
            let bar: CALayer
            if let layers = sublayers, i < layers.count {
                bar = layers[i]
            } else {
                bar = CALayer()
                addSublayer(bar)
            }
            let width = mini ? 1.3 : 1.5
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: 2)
            bar.position = CGPoint(x: 9 + (Double(i) - 2.5) * width * 2, y: 6)
            bar.cornerRadius = width / 2
            bar.backgroundColor = color
            bar.opacity = playing ? 0.72 : 0.28
            if !playing || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                bar.removeAnimation(forKey: "breath")
                bar.bounds.size.height = playing ? beat.0[0] : 2
            } else if bar.animation(forKey: "breath") == nil {
                let animation = CAKeyframeAnimation(keyPath: "bounds.size.height")
                animation.values = beat.0.map { $0 * (mini ? 0.81 : 1) }
                animation.keyTimes = beat.1
                animation.timingFunctions = Array(
                    repeating: CAMediaTimingFunction(controlPoints: 0.45, 0.05, 0.55, 0.95),
                    count: beat.0.count - 1)
                animation.duration = beat.2
                animation.beginTime = CACurrentMediaTime() + beat.3
                animation.repeatCount = .infinity
                bar.add(animation, forKey: "breath")
            }
        }
    }
}

@MainActor final class Scrubber: Canvas {
    let media: Media
    private var hovering = false
    private var fraction: Double?
    private var timer: Timer?
    var dragging: Bool { identity != nil }
    var ticking: Bool { timer?.isValid == true }
    private var identity: [String?]?
    init(_ media: Media) {
        self.media = media
        super.init(frame: CGRect(x: 22, y: 73, width: 424, height: 20))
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
        guard media.track?.supports(24) == true else { return }
        identity = media.track?.identity
        mouseDragged(with: event)
    }
    override func mouseDragged(with event: NSEvent) {
        guard identity != nil, identity == media.track?.identity else { return }
        fraction = min(1, max(0, (convert(event.locationInWindow, from: nil).x - 47) / 330))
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
            return String(format: "%d:%02d", Int(t) / 60, Int(t) % 60)
        }
        label(time(elapsed), CGRect(x: 0, y: 0, width: 44, height: 20), 10, color: ink(0.48), digits: true)
        label(
            "−" + time(total - elapsed), CGRect(x: 380, y: 0, width: 44, height: 20), 10,
            color: ink(0.48), alignment: .right, digits: true)
        let hot = (hovering || fraction != nil) && media.track?.supports(24) == true
        let height = hot ? 5.5 : 3.5
        var rail = CGRect(x: 47, y: 10 - height / 2, width: 330, height: height)
        fill(rail, height / 2, ink(0.14))
        rail.size.width *= total > 0 ? elapsed / total : 0
        fill(rail, height / 2, ink(0.9))
        if hot { fill(CGRect(x: rail.maxX - 4, y: 6, width: 8, height: 8), 4, .white) }
    }
}
