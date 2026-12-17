import AppKit
import AtollCore
import ImageIO
import Observation

struct Artwork: Sendable {
    let image: CGImage
    let color: CGColor
    /// NetEase sometimes ships a flat white or empty placeholder; the island draws its own card instead.
    let blank: Bool

    init?(_ bytes: Data) {
        let options =
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: 248,
            ] as CFDictionary
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
            let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options)
        else { return nil }
        image = thumbnail
        color = SpectrumColor.accent(thumbnail)
        blank = Self.isBlank(thumbnail)
    }

    /// Samples an 8×8 grid: near-white with almost no variance, or almost fully transparent, carries no cover.
    static func isBlank(_ image: CGImage) -> Bool {
        let side = 8
        guard
            let grid = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let pixels = grid.data?.assumingMemoryBound(to: UInt8.self)
        else { return false }
        grid.interpolationQuality = .medium
        grid.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var opaque = 0
        var sum = 0.0
        var squares = 0.0
        var spread = 0.0
        for offset in stride(from: 0, to: side * side * 4, by: 4) where pixels[offset + 3] > 24 {
            let alpha = Double(pixels[offset + 3])
            let r = Double(pixels[offset]) / alpha
            let g = Double(pixels[offset + 1]) / alpha
            let b = Double(pixels[offset + 2]) / alpha
            let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
            opaque += 1
            sum += luma
            squares += luma * luma
            spread = max(spread, max(r, g, b) - min(r, g, b))
        }
        guard opaque > side * side / 20 else { return true }
        let mean = sum / Double(opaque)
        let variance = squares / Double(opaque) - mean * mean
        return mean > 0.96 && variance < 0.0015 && spread < 0.08
    }
}

@MainActor private final class CoverCache {
    private(set) var artwork: Artwork?
    private var identity: [String?]?
    private var trackGeneration = Generation()
    private var decoding: Task<Void, Never>?
    private var fingerprint: Int?
    private var placeholder: Task<Void, Never>?
    var changed: () -> Void = {}

    func accept(_ next: Track?) {
        let changedSong = identity != next?.identity
        if changedSong {
            trackGeneration.advance()
            decoding?.cancel()
            placeholder?.cancel()
            fingerprint = nil
            if next == nil {
                artwork = nil
            } else if artwork != nil {
                placeholder = Task { [weak self] in
                    do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
                    self?.artwork = nil
                    self?.changed()
                }
            }
        }
        identity = next?.identity
        guard let data = next?.artworkData, !data.isEmpty, fingerprint != data.hashValue else { return }
        fingerprint = data.hashValue
        let token = trackGeneration.advance()
        decoding?.cancel()
        decoding = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let result = await Task.detached(priority: .utility) { Artwork(data) }.value
            guard let self, self.trackGeneration.accepts(token) else { return }
            guard let result else {
                self.fingerprint = nil
                return
            }
            self.placeholder?.cancel()
            self.artwork = result
            self.changed()
        }
    }

}

@MainActor @Observable final class Media {
    private(set) var slots = MediaSources()
    var track: Track? { slots.current }
    var artwork: Artwork? {
        let art = slots.selected == .netEase ? primaryCover.artwork : otherCover.artwork
        return art?.blank == true ? nil : art
    }
    var clock: Playback { slots.selected == .netEase ? primaryClock : otherClock }
    private let primaryCover = CoverCache()
    private let otherCover = CoverCache()
    private var primaryClock = Playback(elapsed: 0, duration: 0, rate: 0, playing: false)
    private var otherClock = Playback(elapsed: 0, duration: 0, rate: 0, playing: false)
    private let controlling: Bool
    private var snapshotGeneration = Generation()
    private var transportTask: Task<Void, Never>?
    private var bundle: Bundle = .main
    var autoPause: Bool {
        get { slots.autoPause }
        set { slots.autoPause = newValue }
    }
    var canSend: Bool { track != nil && track?.session == slots.active }
    var needsTargetedTransport: Bool { track?.isNetEase == true && (!canSend || slots.dual) }
    private var stream: Process?
    private var retries = 0
    private let commands = DispatchQueue(label: "atoll.controls")
    var changed: () -> Void = {}
    let favorites: Favorites

    init(favorites: Favorites = Favorites(), controlling: Bool = false) {
        self.controlling = controlling
        self.favorites = favorites
        primaryCover.changed = { [weak self] in self?.changed() }
        otherCover.changed = { [weak self] in self?.changed() }
        favorites.changed = { [weak self] in self?.changed() }
    }

    func toggleFavorite() {
        favorites.toggle(track) { self.send(106) }
    }

    func select(_ source: Source) {
        slots.select(source)
        publish()
    }

    private func publish() {
        if slots.temporary == nil { otherCover.accept(nil) }
        favorites.refresh(track)
        changed()
    }

    func accept(_ next: Track?) {
        let last = slots.active
        let effects = slots.receive(next)
        if let next, next.isNetEase {
            snapshotGeneration.advance()
            primaryClock = next.playback()
            primaryCover.accept(next)
        } else if let next, slots.temporary != nil {
            otherClock = next.playback()
            otherCover.accept(next)
        }
        publish()
        if effects.contains(.pauseNetEase) {
            pausePrimary()
        } else if next?.isNetEase != true && (last != slots.active || slots.primary == nil) {
            refreshPrimary()
        }
    }

    func quitPrimary() {
        snapshotGeneration.advance()
        transportTask?.cancel()
        slots.quitNetEase()
        primaryCover.accept(nil)
        publish()
    }

    private var netEasePID: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: Track.netEaseID).first?.processIdentifier
    }

    func refreshPrimary() {
        guard controlling, netEasePID != nil else { return }
        if !slots.primaryRunning {
            slots.primaryRunning = true
            changed()
        }
        let token = snapshotGeneration.advance()
        let bundle = bundle
        Task { [weak self] in
            let value = await Task.detached { Self.snapshot(bundle: bundle, primary: true) }.value
            guard let self, self.snapshotGeneration.accepts(token), let value, value.isNetEase else { return }
            let effects = self.slots.snapshot(value)
            self.primaryCover.accept(value)
            self.primaryClock = value.playback()
            self.publish()
            if effects.contains(.pauseNetEase) { self.pausePrimary() }
        }
    }

    private func pausePrimary() {
        guard controlling, let pid = netEasePID, AXIsProcessTrusted(), let video = slots.temporary?.session else {
            return
        }
        transportTask?.cancel()
        transportTask = Task { [weak self] in
            guard !Task.isCancelled, self?.slots.temporary?.session == video,
                self?.slots.temporary?.playing == true, self?.autoPause == true
            else { return }
            _ = await Task.detached { NetEaseMenu.transport(pid: pid, action: .pause) }.value
            try? await Task.sleep(for: .milliseconds(210))
            if !Task.isCancelled { self?.refreshPrimary() }
        }
    }

    func resumePrimary() {
        guard controlling, let pid = netEasePID, favorites.checkAccess(userInitiated: true) else { return }
        let plan = slots.resumePlan()
        guard plan.contains(.playNetEase) else { return }
        let bundle = bundle
        let expected = slots.temporary?.session
        transportTask?.cancel()
        transportTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let ready = await Task.detached { NetEaseMenu.ready(pid: pid, action: .play) }.value
            guard ready, !Task.isCancelled, self?.slots.temporary?.session == expected else { return }
            if case .pauseTemporary(let session) = plan.first {
                let ok = await Task.detached {
                    Self.checkedCommand(["send", "1"], for: session, bundle: bundle)
                }.value
                guard ok else { return }
            }
            guard !Task.isCancelled, let self,
                self.slots.temporary == nil || self.slots.temporary?.session == expected
            else { return }
            self.slots.dismissTemporary()
            self.publish()
            _ = await Task.detached { NetEaseMenu.transport(pid: pid, action: .play) }.value
            try? await Task.sleep(for: .milliseconds(220))
            if !Task.isCancelled { self.refreshPrimary() }
        }
    }

    func togglePlayback() {
        guard let track else { return }
        if needsTargetedTransport {
            if track.playing != true {
                resumePrimary()
            } else if controlling, let pid = netEasePID, favorites.checkAccess(userInitiated: true) {
                Task { [weak self] in
                    _ = await Task.detached { NetEaseMenu.transport(pid: pid, action: .pause) }.value
                    try? await Task.sleep(for: .milliseconds(200))
                    self?.refreshPrimary()
                }
            }
        } else {
            let direct = track.playing == true ? 1 : 0
            send(track.supports(direct) ? direct : 2)
        }
    }

    private nonisolated static func snapshot(bundle: Bundle, primary: Bool) -> Track? {
        let args = ["get", "--micros"] + (primary ? ["--bundle-id=" + Track.netEaseID] : ["--no-artwork"])
        guard let process = adapter(args, bundle: bundle) else { return nil }
        let output = Pipe()
        process.standardOutput = output
        do {
            try process.run()
            let data = try output.fileHandleForReading.readToEnd() ?? Data()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let decoder = JSONDecoder()
            if primary {
                let rows = try decoder.decode([Track].self, from: data)
                return rows.first { $0.playing == true } ?? rows.first
            }
            return try decoder.decode(Track.self, from: data)
        } catch { return nil }
    }

    private nonisolated static func checkedCommand(_ args: [String], for session: Session, bundle: Bundle) -> Bool
    {
        guard !session.app.isEmpty, let target = snapshot(bundle: bundle, primary: false),
            target.session == session, let process = adapter(args, bundle: bundle)
        else { return false }
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch { return false }
    }

    private nonisolated static func adapter(_ arguments: [String], bundle: Bundle = .main) -> Process? {
        guard let script = bundle.path(forResource: "mediaremote-adapter", ofType: "pl"),
            let framework = bundle.privateFrameworksURL?.appendingPathComponent(
                "MediaRemoteAdapter.framework")
        else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [script, framework.path] + arguments
        return process
    }

    func send(_ id: Int) {
        guard track?.supports(id) == true else { return }
        execute(["send", String(id)])
    }

    func seek(_ fraction: Double) {
        guard track?.supports(24) == true, clock.duration > 0 else { return }
        execute(["seek", String(format: "%.0f", min(1, max(0, fraction)) * clock.duration * 1e6)])
    }

    private func execute(_ arguments: [String]) {
        guard controlling, canSend, let target = track?.session else { return }
        let bundle = bundle
        commands.async { _ = Self.checkedCommand(arguments, for: target, bundle: bundle) }
    }

    func start(bundle: Bundle = .main) {
        self.bundle = bundle
        if controlling { slots.primaryRunning = netEasePID != nil }
        guard let process = Self.adapter(["stream", "--micros", "--no-diff", "--debounce=80"], bundle: bundle)
        else { return }
        let pipe = Pipe()
        process.standardOutput = pipe
        do { try process.run() } catch {
            NSLog("Media unavailable: %@", error.localizedDescription)
            return
        }
        stream = process
        // Blocking reads stay on a dedicated queue, never on the main actor.
        DispatchQueue(label: "atoll.stream").async { [weak self] in
            var pending = Data()
            let decoder = JSONDecoder()
            while true {
                let chunk = pipe.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                pending.append(chunk)
                while let end = pending.firstIndex(of: 10) {
                    let line = pending[..<end]
                    if end == pending.index(before: pending.endIndex) {
                        pending = Data()
                    } else {
                        pending.removeSubrange(...end)
                    }
                    guard let event = try? decoder.decode(Event.self, from: line) else { continue }
                    DispatchQueue.main.async { [weak self] in
                        guard self?.stream === process else { return }
                        self?.retries = 0
                        self?.accept(event.payload.title == nil ? nil : event.payload)
                    }
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.stream === process else { return }
                self.accept(nil)
                self.retries += 1
                guard self.retries <= 4 else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(1 << self.retries)) { [weak self] in
                    if self?.stream === process { self?.start(bundle: bundle) }
                }
            }
        }
    }

    func stop() {
        favorites.setVisible(false)
        transportTask?.cancel()
        snapshotGeneration.advance()
        if stream?.isRunning == true { stream?.terminate() }
        stream = nil
    }
}
