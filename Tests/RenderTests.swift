import AppKit
import Testing

@testable import Atoll
@testable import AtollCore

// Render only our own views. This never reads a display or requests screen recording.
@MainActor @Test func renderSurfaces() async throws {
    _ = NSApplication.shared
    let media = Media()
    let panel = Panel(screen: try #require(NSScreen.screens.first), media: media)
    defer { panel.close() }
    let directory = ProcessInfo.processInfo.environment["ATOLL_RENDER_DIR"]
    let view = panel.island
    let track = try JSONDecoder().decode(
        Track.self,
        from: Data(
            """
            {"bundleIdentifier":"com.netease.163music","title":"难念的经","artist":"周华健","playing":true,"durationMicros":288624041,
             "elapsedTimeMicros":175099020,"playbackRate":1}
            """.utf8))
    media.accept(track)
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
    for (name, page) in [("pill", Surface.pill), ("music", .music), ("tasks", .tasks(5))] {
        view.frame = CGRect(origin: .zero, size: page.size)
        view.refresh(page)
        view.layoutSubtreeIfNeeded()
        #expect(view.frame.size == page.size)
        #expect(view.scrubber.isHidden == (page != .music))
        if let directory {
            try await Task.sleep(for: .milliseconds(360))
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
