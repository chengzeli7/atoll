import AppKit
import AtollCore

@MainActor final class Settings: Canvas {
    enum Section { case general, system }
    let playback = NSSwitch()
    let pause = NSSwitch()
    private let preferences: Preferences
    let permission: Control
    let generalTab: Control
    let systemTab: Control
    private var timer: Timer?
    private var trusted = false
    private let check: () -> Bool
    /// Kept across visits so the gear reopens the section that was last used.
    private(set) var section = Section.general
    private var mountedStatus: SystemStatus?
    var monitoring: Bool { timer?.isValid == true }
    var status: SystemStatus {
        if let mountedStatus { return mountedStatus }
        let view = SystemStatus(preferences)
        view.isHidden = true
        addSubview(view, positioned: .below, relativeTo: generalTab)
        mountedStatus = view
        return view
    }

    init(
        _ preferences: Preferences, check: @escaping () -> Bool = { AXIsProcessTrusted() },
        openAccess: @escaping () -> Void
    ) {
        self.preferences = preferences
        self.check = check
        permission = Control(
            CGRect(x: 396, y: 118, width: 94, height: 26), "定位当前应用并开启辅助功能",
            rest: 0.09, hover: 0.16, action: openAccess)
        var choose: (Section) -> Void = { _ in }
        generalTab = Control(CGRect(x: 16, y: 7, width: 48, height: 24), "通用设置", hover: 0.06) { choose(.general) }
        systemTab = Control(CGRect(x: 68, y: 7, width: 48, height: 24), "本机状态", hover: 0.06) { choose(.system) }
        super.init(frame: CGRect(x: 0, y: 0, width: 514, height: 172))
        wantsLayer = true
        // Only `show(true)` reveals the page, so nothing samples before it is on screen.
        isHidden = true
        choose = { [weak self] in self?.select($0) }
        for tab in [generalTab, systemTab] {
            tab.imagePosition = .noImage
            addSubview(tab)
        }
        for (index, toggle) in [playback, pause].enumerated() {
            toggle.controlSize = .small
            toggle.sizeToFit()
            toggle.setFrameOrigin(
                CGPoint(x: 490 - toggle.frame.width, y: CGFloat(51 + 40 * index) - toggle.frame.height / 2))
            toggle.target = self
            toggle.action = #selector(change(_:))
            toggle.setAccessibilityLabel(index == 0 ? "合上时显示播放信息" : "外部视频开播自动暂停网易云")
            addSubview(toggle)
        }
        permission.imagePosition = .noImage
        permission.title = "去开启 ↗"
        permission.font = .systemFont(ofSize: 12, weight: .medium)
        addSubview(permission)
        styleTabs()
    }

    required init?(coder: NSCoder) { nil }

    @objc private func change(_ sender: NSSwitch) {
        do {
            if sender === playback { try preferences.toggle() } else { try preferences.toggleAutoPause() }
        } catch { NSApp.presentError(error) }
        update()
    }

    func update() {
        playback.state = preferences.showPlayback ? .on : .off
        pause.state = preferences.autoPause ? .on : .off
        trusted = check()
        let general = section == .general
        playback.isHidden = !general
        pause.isHidden = !general
        permission.isHidden = trusted || !general
        mountedStatus?.update()
        needsDisplay = true
    }

    /// Switches between the two sections in place; the page frame never changes.
    func select(_ next: Section) {
        guard next != section else { return }
        section = next
        if !isHidden && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.18
            fade.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            layer?.add(fade, forKey: "section")
        }
        styleTabs()
        if !isHidden { show(true) }
    }

    private func styleTabs() {
        for (tab, title, on) in [(generalTab, "通用", section == .general), (systemTab, "本机", section == .system)] {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            tab.attributedTitle = NSAttributedString(
                string: title,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 13, weight: on ? .semibold : .medium),
                    .foregroundColor: ink(on ? 1 : 0.45), .paragraphStyle: style,
                ])
            tab.setAccessibilitySelected(on)
        }
    }

    func show(_ visible: Bool) {
        isHidden = !visible
        let general = section == .general
        if !visible || !general {
            timer?.invalidate()
            timer = nil
        }
        if !visible || general { mountedStatus?.stop() }
        guard visible else { return }
        update()
        if general {
            mountedStatus?.isHidden = true
        } else {
            status.isHidden = false
            status.start()
            return
        }
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] tick in
            guard let self else {
                tick.invalidate()
                return
            }
            MainActor.assumeIsolated {
                if self.trusted != self.check() { self.update() }
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        fill((section == .general ? generalTab : systemTab).frame, 12, ink(0.1))
        guard section == .general else { return }
        for (index, text) in ["合上时显示播放信息", "外部视频开播自动暂停网易云", "辅助功能权限"].enumerated() {
            let y = CGFloat(51 + index * 40)
            label(text, CGRect(x: 26, y: y - 10, width: 300, height: 20), 13, color: ink(0.88))
            if index != 2 { fill(CGRect(x: 26, y: y + 20, width: 464, height: 0.5), 0, ink(0.1)) }
        }
        let x: CGFloat = trusted ? 440 : 333
        fill(CGRect(x: x, y: 128, width: 6, height: 6), 3, trusted ? .systemGreen : amber)
        label(trusted ? "已授权" : "未授权", CGRect(x: x + 12, y: 121, width: 42, height: 20), 12, color: ink(0.66))
    }
}

@MainActor final class SourceStrip: Canvas {
    private let media: Media
    private let primary: Control
    private let other: Control
    private let resume: Control
    init(media: Media) {
        self.media = media
        primary = Control(CGRect(x: 0, y: 0, width: 130, height: 24), "查看网易云音乐") { [weak media] in
            media?.select(.netEase)
        }
        other = Control(CGRect(x: 166, y: 0, width: 176, height: 24), "查看临时媒体") { [weak media] in
            media?.select(.temporary)
        }
        resume = Control(CGRect(x: 130, y: 0, width: 26, height: 24), "暂停临时媒体并续播网易云", hover: 0.16) {
            [weak media] in
            media?.select(.netEase)
            media?.resumePrimary()
        }
        super.init(frame: CGRect(x: 168, y: 52, width: 342, height: 24))
        for control in [primary, other, resume] { addSubview(control) }
        resume.icon("play.fill", size: 10)
    }
    required init?(coder: NSCoder) { nil }
    func refresh() {
        primary.isEnabled = media.slots.primary != nil
        resume.isHidden = media.slots.primary?.playing != false
        primary.frame.size.width = resume.isHidden ? 156 : 130
        other.toolTip = media.slots.temporary?.title
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        let main = media.slots.primary
        guard let temporary = media.slots.temporary else { return }
        let name: String
        switch temporary.session.app {
        case "com.google.Chrome": name = "Chrome"
        case "company.thebrowser.Browser": name = "Arc"
        case "com.apple.Safari": name = "Safari"
        case "com.microsoft.edgemac": name = "Edge"
        case "org.mozilla.firefox": name = "Firefox"
        case "com.apple.Music": name = "Apple Music"
        default: name = temporary.session.app.split(separator: ".").last.map(String.init) ?? "临时媒体"
        }
        for (track, title, start, width) in [(main, "网易云", 0.0, 156.0), (temporary, name, 166.0, 176.0)] {
            guard let track else {
                label(
                    "网易云 · 暂无曲目", CGRect(x: start, y: 0, width: width, height: 24),
                    11.5, color: ink(0.52), alignment: .center)
                continue
            }
            let selected = media.slots.selected == track.source
            fill(CGRect(x: start, y: 0, width: width, height: 24), 12, ink(selected ? 0.13 : 0.055))
            let active = track.playing == true
            let box = CGRect(
                x: start + 10, y: 0, width: width - 20 - (track.isNetEase && !active ? 22 : 0), height: 24)
            label(
                title + (active ? " · 播放中" : " · 已暂停"), box, 11.5, color: ink(selected ? 0.94 : 0.66),
                weight: selected ? .medium : .regular, alignment: .center)
        }
    }
}
