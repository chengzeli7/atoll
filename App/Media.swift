import AppKit
import AtollCore
import ImageIO
import Observation

struct Artwork: Sendable {
    let image: CGImage
    let color: CGColor

    init?(_ bytes: Data) {
        let options =
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: 176,
            ] as CFDictionary
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
            let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
            let sample = CGContext(
                data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let pixel = sample.data?.assumingMemoryBound(to: UInt8.self)
        else { return nil }
        image = thumbnail
        sample.interpolationQuality = .high
        sample.draw(thumbnail, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        func channel(_ index: Int) -> CGFloat { 0.32 + CGFloat(pixel[index]) / 400 }
        color = CGColor(red: channel(0), green: channel(1), blue: channel(2), alpha: 1)
    }
}

@MainActor @Observable final class Media {
    private(set) var track: Track?
    private(set) var artwork: Artwork?
    private(set) var clock = Playback(elapsed: 0, duration: 0, rate: 0, playing: false)
    private var trackGeneration = Generation()
    private var decoding: Task<Void, Never>?
    private var bytes: Data?
    private var placeholder: Task<Void, Never>?
    private var stream: Process?
    private var retries = 0
    private let commands = DispatchQueue(label: "atoll.controls")
    var changed: () -> Void = {}
    let favorites = Favorites()

    init() {
        favorites.changed = { [weak self] in self?.changed() }
    }

    func toggleFavorite() {
        favorites.toggle(track) { self.send(106) }
    }

    func accept(_ next: Track?) {
        let changedSong = track?.identity != next?.identity
        if changedSong {
            trackGeneration.advance()
            decoding?.cancel()
            placeholder?.cancel()
            bytes = nil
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
        track = next
        favorites.refresh(next)
        if let next { clock = next.playback() }
        changed()
        guard let data = next?.artworkData, !data.isEmpty, bytes != data else { return }
        bytes = data
        let token = trackGeneration.advance()
        decoding?.cancel()
        decoding = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let result = await Task.detached(priority: .utility) { Artwork(data) }.value
            guard let self, self.trackGeneration.accepts(token) else { return }
            guard let result else {
                self.bytes = nil
                return
            }
            self.placeholder?.cancel()
            self.artwork = result
            self.changed()
        }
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
        commands.async {
            guard let process = Media.adapter(arguments) else { return }
            do {
                try process.run()
                process.waitUntilExit()
            } catch { NSLog("Media command failed: %@", error.localizedDescription) }
        }
    }

    func start(bundle: Bundle = .main) {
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
                    pending.removeSubrange(...end)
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
        if stream?.isRunning == true { stream?.terminate() }
        stream = nil
    }
}
