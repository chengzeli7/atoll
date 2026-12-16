import Foundation

public enum Source: Sendable { case netEase, temporary }

public struct Session: Equatable, Sendable {
    public let app: String
    public let pid: Int?
    public let item: String?
}

extension Track {
    public static let netEaseID = "com.netease.163music"
    public var session: Session {
        Session(
            app: parentApplicationBundleIdentifier ?? bundleIdentifier ?? "", pid: processIdentifier,
            item: contentItemIdentifier)
    }
    public var isNetEase: Bool { session.app == Self.netEaseID || bundleIdentifier == Self.netEaseID }
    public var source: Source { isNetEase ? .netEase : .temporary }
}

public struct MediaSources: Sendable {
    public enum Effect: Equatable, Sendable {
        case pauseNetEase
        case pauseTemporary(Session)
        case playNetEase
    }

    public init() {}
    public var autoPause = true
    public var primaryRunning = false
    public private(set) var primary: Track?
    public private(set) var temporary: Track?
    public private(set) var active: Session?
    public private(set) var selected: Source = .netEase
    private var dismissed: Session?
    private var observedPause = false

    public var dual: Bool { (primary != nil || primaryRunning) && temporary != nil }
    public var current: Track? { selected == .netEase ? primary : temporary }
    public var anyPlaying: Bool { primary?.playing == true || temporary?.playing == true }

    public mutating func select(_ source: Source) {
        if (source == .netEase ? primary : temporary) != nil { selected = source }
    }

    // A targeted snapshot can hydrate slot one without claiming the system transport.
    public mutating func snapshot(_ track: Track) -> [Effect] {
        guard track.isNetEase else { return [] }
        let newlyPlaying = primary?.playing != true && track.playing == true
        if primary == nil { selected = .netEase }
        primary = track.metadata
        return autoPause && newlyPlaying && temporary?.playing == true && active == temporary?.session
            ? [.pauseNetEase] : []
    }

    public mutating func receive(_ track: Track?) -> [Effect] {
        active = track?.session
        guard let track else {
            temporary = nil
            observedPause = true
            selected = .netEase
            return []
        }
        if track.isNetEase {
            primary = track.metadata
            if track.playing == true || temporary == nil {
                selected = .netEase
                temporary = nil
            }
            return []
        }
        if let hidden = dismissed, hidden == track.session {
            if track.playing != true {
                observedPause = true
                return []
            }
            if !observedPause { return [] }
        }
        dismissed = nil
        observedPause = false
        let started = track.playing == true && (temporary?.playing != true || temporary?.session != track.session)
        temporary = track.metadata
        if primary == nil { selected = .temporary }
        return autoPause && started && primary?.playing == true ? [.pauseNetEase] : []
    }

    public func resumePlan() -> [Effect] {
        guard let primary, primary.playing != true else { return [] }
        if let temporary, temporary.playing == true {
            guard temporary.session == active else { return [] }
            return [.pauseTemporary(temporary.session), .playNetEase]
        }
        return [.playNetEase]
    }

    public mutating func dismissTemporary() {
        dismissed = temporary?.session
        observedPause = temporary?.playing != true
        temporary = nil
        selected = .netEase
    }

    public mutating func quitNetEase() {
        primaryRunning = false
        primary = nil
        selected = temporary == nil ? .netEase : .temporary
    }
}
