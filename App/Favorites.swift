import AppKit
import ApplicationServices
import AtollCore

enum NetEaseMenu {
    static let bundleID = "com.netease.163music"

    static func liked(title: String, marked: Bool) -> Bool? {
        switch title {
        case "取消喜欢", "取消喜欢歌曲", "取消喜欢这首歌", "Unlike Song": return true
        case "喜欢歌曲", "喜欢这首歌", "Like Song": return marked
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

    static func item(pid: pid_t) -> (AXUIElement, Bool)? {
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
                    let mark = attribute(child, kAXMenuItemMarkCharAttribute) as? String
                    if let liked = liked(title: title, marked: !(mark ?? "").isEmpty) { return (child, liked) }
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
        // Only reflect verified menu state. The application updates it asynchronously.
        for _ in 0..<5 {
            Thread.sleep(forTimeInterval: 0.1)
            if let (_, updated) = item(pid: pid), updated != current { return updated }
        }
        return item(pid: pid)?.1
    }
}

@MainActor final class Favorites {
    private let trusted: () -> Bool
    private(set) var needsAccess = false
    init(trusted: @escaping () -> Bool = { AXIsProcessTrusted() }) {
        self.trusted = trusted
    }

    private func checkAccess(userInitiated: Bool) -> Bool {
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
    private(set) var liked: Bool?
    private(set) var busy = false
    private(set) var message: String?
    var changed: () -> Void = {}

    func refresh(_ track: Track?, force: Bool = false) {
        let key = track.map { [$0.bundleIdentifier] + $0.identity } ?? []
        if key != selection {
            request?.cancel()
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
        }
    }

    func toggle(_ track: Track?, fallback: () -> Void) {
        guard !busy, let track else { return }
        switch track.bundleIdentifier {
        case NetEaseMenu.bundleID:
            guard checkAccess(userInitiated: true) else { return }
            netEase(press: true)
        case "com.apple.Music":
            guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty else {
                return
            }
            let source = """
                tell application id "com.apple.Music"
                    set favorited of current track to not (favorited of current track)
                    return favorited of current track
                end tell
                """
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            liked = error == nil ? result?.booleanValue : nil
            message = liked == nil ? "请检查音乐自动化权限" : nil
            changed()
        default: fallback()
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
            self.liked = state
            self.busy = false
            self.message = state == nil ? "未找到可用的喜欢歌曲菜单，请检查辅助功能权限" : nil
            self.changed()
        }
    }
}
