import AppKit
import ApplicationServices
import AtollCore

enum NetEaseMenu {
    static let bundleID = Track.netEaseID

    static func liked(title: String, marked: Bool) -> Bool? {
        switch title {
        case "取消喜欢", "取消喜欢歌曲", "取消喜欢这首歌", "Unlike Song", "Unlike": return true
        case "喜欢歌曲", "喜欢这首歌", "Like Song", "Like", "喜欢": return marked
        default: return nil
        }
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    enum Transport {
        case play, pause
        func matches(_ title: String) -> Bool {
            switch self {
            case .play: ["播放", "Play"].contains(title)
            case .pause: ["暂停", "Pause"].contains(title)
            }
        }
    }

    static func ready(pid: pid_t, action: Transport) -> Bool {
        guard let element = find(pid: pid, matching: action.matches) else { return false }
        return attribute(element, kAXEnabledAttribute) as? Bool == true
    }

    static func transport(pid: pid_t, action: Transport) -> Bool {
        guard let element = find(pid: pid, matching: action.matches),
            let title = attribute(element, kAXTitleAttribute) as? String, action.matches(title),
            attribute(element, kAXEnabledAttribute) as? Bool == true
        else { return false }
        return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }

    static func item(pid: pid_t) -> (AXUIElement, Bool)? {
        guard let element = find(pid: pid, matching: { liked(title: $0, marked: false) != nil }),
            let title = attribute(element, kAXTitleAttribute) as? String
        else { return nil }
        let mark = attribute(element, kAXMenuItemMarkCharAttribute) as? String
        return liked(title: title, marked: !(mark ?? "").isEmpty).map { (element, $0) }
    }

    private static func find(pid: pid_t, matching: (String) -> Bool) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let bar = attribute(app, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else {
            return nil
        }
        let menuBar = bar as! AXUIElement
        for top in children(menuBar) {
            guard let title = attribute(top, kAXTitleAttribute) as? String,
                ["控制", "Controls", "Control"].contains(title)
            else { continue }
            for menu in children(top) {
                for child in children(menu) {
                    guard let title = attribute(child, kAXTitleAttribute) as? String else { continue }
                    if matching(title) { return child }
                }
            }
        }
        return nil
    }

    static func perform(pid: pid_t, press: Bool) -> Bool? {
        guard let (element, current) = item(pid: pid) else { return nil }
        guard press else { return current }
        guard attribute(element, kAXEnabledAttribute) as? Bool == true,
            AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
        else { return nil }
        Thread.sleep(forTimeInterval: 0.2)
        return item(pid: pid)?.1
    }
}

@MainActor final class Favorites {
    private let trusted: () -> Bool
    private(set) var needsAccess = false
    init(trusted: @escaping () -> Bool = { AXIsProcessTrusted() }) {
        self.trusted = trusted
    }

    func checkAccess(userInitiated: Bool) -> Bool {
        let allowed = trusted()
        if allowed {
            if needsAccess { message = nil }
            needsAccess = false
        } else if userInitiated && !needsAccess {
            needsAccess = true
            message = "请在辅助功能中添加当前运行的 Atoll"
            changed()
        }
        return allowed
    }

    private var selection: [String?] = []
    private var request: Task<Void, Never>?
    private var timer: Timer?
    private var current: Track?
    var monitoring: Bool { timer?.isValid == true }

    func setVisible(_ active: Bool) {
        if !active {
            timer?.invalidate()
            timer = nil
            return
        }
        guard !monitoring else { return }
        let tick = Timer(timeInterval: 1.75, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            MainActor.assumeIsolated {
                guard let current = self.current, !self.busy, self.request == nil else { return }
                self.refresh(current, force: true)
            }
        }
        RunLoop.main.add(tick, forMode: .common)
        timer = tick
        if let current { refresh(current, force: true) }
    }
    private(set) var liked: Bool?
    private(set) var busy = false
    private(set) var message: String?
    var changed: () -> Void = {}

    func refresh(_ track: Track?, force: Bool = false) {
        current = track
        let key = track.map { [$0.bundleIdentifier] + $0.identity } ?? []
        if key != selection {
            request?.cancel()
            request = nil
            selection = key
            liked = nil
            needsAccess = false
            message = nil
            busy = false
        } else if !force || busy {
            return
        }
        if track?.bundleIdentifier == NetEaseMenu.bundleID && checkAccess(userInitiated: false) {
            netEase(press: false)
        } else if track?.bundleIdentifier == "com.apple.Music" && monitoring {
            appleMusic(press: false)
        }
    }

    func toggle(_ track: Track?, fallback: () -> Void) {
        guard !busy, let track else { return }
        switch track.bundleIdentifier {
        case NetEaseMenu.bundleID:
            guard checkAccess(userInitiated: true) else { return }
            netEase(press: true)
        case "com.apple.Music":
            appleMusic(press: true)
        default: fallback()
        }
    }

    private func appleMusic(press: Bool) {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty else {
            return
        }
        if !press {
            let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.Music")
            guard AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, false) == noErr
            else { return }
        }
        let trackAction = press ? "set favorited of current track to not (favorited of current track)" : ""
        let source = """
            tell application id "com.apple.Music"
                \(trackAction)
                return favorited of current track
            end tell
            """
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        let value = error == nil ? result?.booleanValue : nil
        message = value == nil ? "请检查音乐自动化权限" : nil
        if value != liked || press {
            liked = value
            changed()
        }
    }

    private func netEase(press: Bool) {
        guard
            let pid = NSRunningApplication.runningApplications(withBundleIdentifier: NetEaseMenu.bundleID).first?
                .processIdentifier
        else { return }
        request?.cancel()
        busy = press
        if press { changed() }
        request = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let state = await Task.detached { NetEaseMenu.perform(pid: pid, press: press) }.value
            guard let self, !Task.isCancelled else { return }
            self.request = nil
            let notify = self.liked != state || self.busy
            self.liked = state
            self.busy = false
            self.message = state == nil ? "未找到可用的喜欢歌曲菜单，请检查辅助功能权限" : nil
            if notify { self.changed() }
        }
    }
}
