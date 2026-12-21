import AppKit
import AtollCore

/// Live machine status inside settings. Samples only while it is on screen.
@MainActor final class SystemStatus: Canvas {
    let alerts = NSSwitch()
    private let preferences: Preferences
    private let sampler: SystemSampler
    private var timer: Timer?
    private var inFlight = false
    /// Bumped on every start and stop so a late sample from a hidden page is dropped.
    private var session = 0
    private(set) var snapshot: SystemSnapshot?
    private(set) var sampling = false
    static let interval: TimeInterval = 2
    /// The first refresh comes quickly so CPU has a fresh delta shortly after the page opens.
    static let firstDelay: TimeInterval = 0.2

    static let columns: [CGFloat] = [26, 272]
    static let columnWidth: CGFloat = 218
    static let rowCenters: [CGFloat] = [50, 75, 100, 125]
    static let footerCenter: CGFloat = 150
    static let footerWidth = columns[1] + columnWidth - columns[0] - 64
    /// Value slot right of an inline bar.
    static let barValueWidth: CGFloat = 98
    static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)

    init(_ preferences: Preferences, sampler: SystemSampler = SystemSampler()) {
        self.preferences = preferences
        self.sampler = sampler
        super.init(frame: CGRect(x: 0, y: 0, width: 514, height: 172))
        alerts.controlSize = .mini
        alerts.sizeToFit()
        alerts.setFrameOrigin(CGPoint(x: 490 - alerts.frame.width, y: 19.5 - alerts.frame.height / 2))
        alerts.target = self
        alerts.action = #selector(toggleAlerts)
        alerts.setAccessibilityLabel("内存吃紧时提醒")
        alerts.toolTip = "内存吃紧时在灵动岛提醒"
        addSubview(alerts)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        update()
    }

    required init?(coder: NSCoder) { nil }

    @objc private func toggleAlerts() {
        do { try preferences.toggleMemoryAlerts() } catch { NSApp.presentError(error) }
        update()
    }

    func update() {
        alerts.state = preferences.memoryAlerts ? .on : .off
        needsDisplay = true
    }

    func start() {
        update()
        guard !sampling else { return }
        sampling = true
        session += 1
        // Keep any previous CPU reading on screen while a fresh baseline and delta are collected.
        refresh(reset: true)
    }

    func stop() {
        guard sampling else { return }
        sampling = false
        timer?.invalidate()
        timer = nil
        session += 1
        inFlight = false
    }

    private func schedule() {
        guard sampling, timer == nil else { return }
        let tick = Timer(fire: Date(timeIntervalSinceNow: Self.firstDelay), interval: Self.interval, repeats: true) {
            [weak self] tick in
            guard let self else {
                tick.invalidate()
                return
            }
            MainActor.assumeIsolated { self.refresh() }
        }
        RunLoop.main.add(tick, forMode: .common)
        timer = tick
    }

    private func refresh(reset: Bool = false) {
        guard !inFlight else { return }
        inFlight = true
        let ticket = session
        let sampler = sampler
        Task { [weak self] in
            if reset { await sampler.reset() }
            let next = await sampler.sample()
            guard let self, self.session == ticket else { return }
            self.inFlight = false
            self.apply(next)
            if reset { self.schedule() }
        }
    }

    func apply(_ next: SystemSnapshot) {
        var merged = next
        if merged.cpu == nil { merged.cpu = snapshot?.cpu }
        snapshot = merged
        setAccessibilityLabel(Self.summary(merged))
        needsDisplay = true
    }

    static func summary(_ s: SystemSnapshot) -> String {
        let text = Values(s)
        let parts = [
            "CPU \(text.cpu)", "内存 \(text.memory)", "内存压力\(text.pressure)",
            "空闲 \(s.freePercent.map { "\($0)%" } ?? SystemFormat.placeholder)",
            "Swap \(text.swap)", "电池 \(text.battery)", "热状态\(text.thermal)",
        ]
        return "本机状态：" + parts.joined(separator: "，")
    }

    /// Text shown in each fixed slot, exposed so tests can check worst cases against the layout.
    struct Values: Equatable {
        var cpu, memory, pressure, free, swap, disk, battery, thermal, uptime, top: String

        @MainActor init(_ s: SystemSnapshot?) {
            let dash = SystemFormat.placeholder
            cpu = SystemFormat.percent(s?.cpu)
            memory = s.map { $0.memoryTotal > 0 ? SystemFormat.pair($0.memoryUsed, $0.memoryTotal) : dash } ?? dash
            pressure = s?.pressure?.text ?? dash
            free = s?.freePercent.map { "空闲 \($0)%" } ?? dash
            swap = s.map { SystemFormat.swap(used: $0.swapUsed, total: $0.swapTotal) } ?? dash
            disk = s?.diskFree.map { "可用 " + SystemFormat.bytes($0, decimal: true) } ?? dash
            battery = s?.battery?.text ?? dash
            thermal = s?.thermal.text ?? dash
            uptime = s.map { SystemFormat.uptime($0.uptime) } ?? dash
            top = SystemStatus.fittedTop(s?.top ?? [])
        }
    }

    /// Shorten names first so even the last group's memory reading remains visible.
    static func fittedTop(_ rows: [ProcessUsage]) -> String {
        let font = Typeface.font(12)
        var line = SystemFormat.top(rows)
        guard Typeface.width(line, font: font) > footerWidth else { return line }
        var low = 0
        var high = rows.map(\.name.count).max() ?? 0
        while low <= high {
            let limit = (low + high) / 2
            let candidate = SystemFormat.top(rows.map { row in
                guard row.name.count > limit + 1 else { return row }
                return ProcessUsage(name: String(row.name.prefix(limit)) + "…", bytes: row.bytes)
            })
            if Typeface.width(candidate, font: font) <= footerWidth {
                line = candidate
                low = limit + 1
            } else {
                high = limit - 1
            }
        }
        return line
    }

    private func color(_ strain: MemoryStrain) -> NSColor {
        switch strain {
        case .calm: ink(0.85)
        case .tight: amber
        case .critical: .systemRed
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        label(
            "吃紧时提醒", CGRect(x: alerts.frame.minX - 108, y: 10, width: 100, height: 19), 11, color: ink(0.5),
            alignment: .right)
        let s = snapshot
        let text = Values(s)
        let (left, right) = (Self.columns[0], Self.columns[1])
        let rows = Self.rowCenters
        for column in Self.columns {
            for center in rows {
                fill(CGRect(x: column, y: center + 12, width: Self.columnWidth, height: 0.5), 0, ink(0.1))
            }
        }
        meter(left, rows[0], "CPU", fraction: s?.cpu, tint: ink(0.85), value: text.cpu)
        meter(
            left, rows[1], "内存", fraction: s?.memoryFraction, tint: color(s?.strain ?? .calm), value: text.memory)
        name("压力", left, rows[2])
        if let pressure = s?.pressure {
            let dot: NSColor =
                switch pressure {
                case .normal: .systemGreen
                case .warning: amber
                case .critical: .systemRed
                }
            fill(CGRect(x: left + 44, y: rows[2] - 3, width: 6, height: 6), 3, dot)
        }
        label(text.pressure, CGRect(x: left + 56, y: rows[2] - 10, width: 60, height: 20), 12, color: ink(0.88))
        let freeColor: NSColor =
            switch s?.freePercent.map({ MemoryStrain(pressure: .normal, freePercent: $0) }) {
            case .tight?: amber
            case .critical?: .systemRed
            default: ink(0.92)
            }
        value(text.free, left, rows[2], color: freeColor)
        name("Swap", left, rows[3])
        value(text.swap, left, rows[3])
        name("磁盘", right, rows[0])
        value(text.disk, right, rows[0])
        name("电池", right, rows[1])
        value(text.battery, right, rows[1])
        name("热状态", right, rows[2])
        let hot: NSColor =
            switch s?.thermal {
            case .serious?: amber
            case .critical?: .systemRed
            default: ink(0.92)
            }
        value(text.thermal, right, rows[2], color: hot)
        name("开机", right, rows[3])
        value(text.uptime, right, rows[3])
        name("占用最多", left, Self.footerCenter)
        label(
            text.top, CGRect(x: left + 64, y: Self.footerCenter - 10, width: Self.footerWidth, height: 20),
            12, color: ink(0.78))
    }

    private func name(_ text: String, _ column: CGFloat, _ center: CGFloat) {
        label(text, CGRect(x: column, y: center - 10, width: 64, height: 20), 12, color: ink(0.55))
    }

    private func value(_ text: String, _ column: CGFloat, _ center: CGFloat, color: NSColor = ink(0.92)) {
        label(
            text, CGRect(x: column + 64, y: center - 10, width: Self.columnWidth - 64, height: 20), 12, color: color,
            alignment: .right, digits: true)
    }

    private func meter(
        _ column: CGFloat, _ center: CGFloat, _ title: String, fraction: Double?, tint: NSColor, value text: String
    ) {
        name(title, column, center)
        let track = CGRect(x: column + 44, y: center - 1.5, width: 72, height: 3)
        fill(track, 1.5, ink(0.14))
        if let fraction, fraction > 0 {
            fill(CGRect(x: track.minX, y: track.minY, width: max(3, track.width * fraction), height: 3), 1.5, tint)
        }
        label(
            text,
            CGRect(
                x: column + Self.columnWidth - Self.barValueWidth, y: center - 10, width: Self.barValueWidth,
                height: 20), 12, color: ink(0.92), alignment: .right, digits: true)
    }
}
