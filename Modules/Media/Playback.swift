import Foundation

public struct Playback: Sendable {
    public let duration: Double
    public let rate: Double
    public let base: Double
    let instant: ContinuousClock.Instant

    public init(
        elapsed: Double, duration: Double, rate: Double, playing: Bool,
        age: Double = 0, now: ContinuousClock.Instant = .now
    ) {
        self.duration = max(0, duration)
        self.rate = playing ? max(0, rate) : 0
        base = elapsed + max(0, age) * self.rate
        instant = now
    }

    public func elapsed(at now: ContinuousClock.Instant = .now) -> Double {
        let delta = instant.duration(to: now).components
        let seconds = Double(delta.seconds) + Double(delta.attoseconds) / 1e18
        return min(duration, max(0, base + rate * seconds))
    }
}

public struct Generation: Sendable {
    private var current: UInt64 = 0
    public init() {}
    @discardableResult public mutating func advance() -> UInt64 {
        current &+= 1
        return current
    }
    public func accepts(_ token: UInt64) -> Bool { token == current }
}

public struct Event: Decodable, Sendable {
    public let payload: Track
}

public struct Track: Decodable, Sendable {
    struct Command: Decodable, Sendable {
        let id: Int
        let enabled: Bool?
    }
    public let title, artist, album, bundleIdentifier, contentItemIdentifier: String?
    public let playing, isLiked: Bool?
    public let parentApplicationBundleIdentifier: String?
    public let processIdentifier: Int?
    public private(set) var artworkData: Data?

    var metadata: Track {
        var copy = self
        copy.artworkData = nil
        return copy
    }
    let durationMicros, elapsedTimeMicros, playbackRate, timestampEpochMicros: Double?
    let supportedCommands: [Command]?
    public var identity: [String?] { [title, artist, album] }
    public func supports(_ id: Int) -> Bool {
        supportedCommands?.contains { $0.id == id && $0.enabled == true } ?? [0, 1, 2, 4, 5].contains(id)
    }
    public func playback(date: Date = .now) -> Playback {
        let age = timestampEpochMicros.map { date.timeIntervalSince1970 - $0 / 1e6 } ?? 0
        return Playback(
            elapsed: (elapsedTimeMicros ?? 0) / 1e6, duration: (durationMicros ?? 0) / 1e6,
            rate: playbackRate ?? 1, playing: playing == true, age: elapsedTimeMicros == nil ? 0 : age)
    }
}
