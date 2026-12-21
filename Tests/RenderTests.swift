import AppKit
import Testing

@testable import Atoll
@testable import AtollCore

// Render only our own views. This never reads a display or requests screen recording.
@MainActor @Test func renderSurfaces() async throws {
    _ = NSApplication.shared
    let media = Media(favorites: Favorites(trusted: { false }))
    let panel = Panel(screen: try #require(NSScreen.screens.first), media: media)
    defer { panel.close() }
    let directory = ProcessInfo.processInfo.environment["ATOLL_RENDER_DIR"]
    let view = panel.island
    var authorized = false
    view.accessStatus = { authorized }
    func loadCover(light: Bool) async throws {
        var payload: [String: Any] = [
            "bundleIdentifier": "com.netease.163music", "playing": true,
            "title": light ? "孔雀" : "难念的经", "artist": light ? "象乐队" : "周华健",
            "durationMicros": light ? 242_000_000 : 288_000_000,
            "elapsedTimeMicros": light ? 45_000_000 : 96_000_000,
            "playbackRate": 0, "isLiked": !light,
        ]
        if let folder = ProcessInfo.processInfo.environment["ATOLL_FIXTURES"] {
            let url = URL(fileURLWithPath: folder).appendingPathComponent(light ? "light.svg" : "dark.svg")
            let art = try #require(NSImage(contentsOf: url))
            let tiff = try #require(art.tiffRepresentation)
            let png = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
            payload["artworkData"] = png.base64EncodedString()
        }
        let track = try JSONDecoder().decode(Track.self, from: JSONSerialization.data(withJSONObject: payload))
        let previous = media.artwork?.image
        media.accept(track)
        if payload["artworkData"] != nil {
            let limit = ContinuousClock.now.advanced(by: .seconds(2))
            while media.artwork?.image === previous && ContinuousClock.now < limit {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(media.artwork != nil)
        }
    }
    try await loadCover(light: false)
    let tasks = try #require(
        TodoFile.decode(
            Data(
                """
                {"schemaVersion":1,"items":[
                  {"id":"1","title":"确认首页交互稿","bucket":"needs_you","status":"待拍板","source":"设计"},
                  {"id":"2","title":"回归测试","bucket":"working","source":"CI","progress":0.64},
                  {"id":"3","title":"整理发布说明","bucket":"working","status":"编写中"},
                  {"id":"4","title":"同步接口变更","bucket":"waiting","status":"待联调"},
                  {"id":"5","title":"检查耳机切换","bucket":"waiting","status":"待验证"}]}
                """.utf8)))
    view.tasks.replace(tasks)
    for (name, page) in [
        ("pill", Surface.pill), ("music", .music), ("tasks", .tasks(5)), ("light", .music), ("dual", .music),
        ("video", .music), ("settings", .settings), ("authorized", .settings), ("system", .settings),
        ("unread", .pill), ("unread-idle", .idle), ("unread-rail", .music),
        ("inbox", .inbox(3)), ("inbox-empty", .inbox(0)),
        ("alert", .alert(notch: view.hardwareWidth > 0)), ("alert-flat", .alert(notch: false)),
    ] {
        if name == "authorized" { authorized = true }
        if name == "system" { view.settings.select(.system) }
        if name == "unread" {
            view.unread = [
                Alert(
                    id: "1", source: "feishu", priority: .quiet, title: "王五：周会纪要已更新", summary: "请在周四前补充你负责的部分",
                    url: URL(string: "https://example.com"), createdAt: .now.addingTimeInterval(-300)),
                Alert(id: "2", source: "z3", priority: .quiet, title: "Atoll PR 已全绿", summary: "可以合入 main"),
                Alert(
                    id: "3", source: "feishu", priority: .quiet, title: "设计评审改到下午三点", summary: "",
                    createdAt: .now.addingTimeInterval(-7200)),
            ]
        }
        if name == "inbox-empty" { view.unread = [] }
        if name == "alert" {
            view.alert = Alert(
                id: "a", source: "z3", priority: .interrupt, title: "需要你拍板", summary: "Atoll 通知方案等你确认后合入")
        }
        if name == "light" { try await loadCover(light: true) }
        if name == "dual" {
            media.accept(
                try JSONDecoder().decode(
                    Track.self,
                    from: Data(
                        #"{"title":"孔雀","artist":"象乐队","bundleIdentifier":"com.netease.163music","playing":false,"elapsedTimeMicros":45000000,"durationMicros":242000000}"#
                            .utf8)))
            media.accept(
                try JSONDecoder().decode(
                    Track.self,
                    from: Data(
                        #"{"title":"X · 城市漫游","bundleIdentifier":"com.google.Chrome","playing":true,"elapsedTimeMicros":8000000,"durationMicros":52000000}"#
                            .utf8)))
            #expect(media.slots.dual && media.track?.isNetEase == true)
        }
        if name == "video" { media.select(.temporary) }
        view.frame = CGRect(origin: .zero, size: page.size)
        view.refresh(page)
        if name == "settings" { view.settings.select(.general) }
        view.layoutSubtreeIfNeeded()
        #expect(view.frame.size == page.size)
        #expect(view.scrubber.isHidden == (page != .music))
        if case .inbox(let count) = page {
            #expect(view.pages.selected == .inbox)
            #expect(view.inbox.isHidden == (count == 0))
            #expect(view.clearButton.isHidden == (count == 0))
            #expect(view.pages.unreadDot.isHidden == (count == 0))
        }
        if page == .inbox(0) {
            // Check the actual centered message, excluding the header and the rail.
            let text = CGRect(x: 200, y: 98, width: 114, height: 20)
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: text))
            view.cacheDisplay(in: text, to: bitmap)
            let hasText = (0..<bitmap.pixelsHigh).contains { y in
                (0..<bitmap.pixelsWide).contains { x in
                    (bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.redComponent ?? 0) > 0.5
                }
            }
            #expect(hasText)
        }
        if let directory {
            try await Task.sleep(for: .milliseconds(700))
            view.layoutSubtreeIfNeeded()
            let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            let image = try #require(rep.representation(using: .png, properties: [:]))
            try image.write(to: URL(fileURLWithPath: directory).appendingPathComponent(name + ".png"))
            print(
                "Render \(name) top=\(view.safeTop) cutout=\(view.hardwareWidth) pixels=\(rep.pixelsWide)x\(rep.pixelsHigh)"
            )
        }
    }
    view.refresh(.idle)
}
