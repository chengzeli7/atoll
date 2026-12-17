import CoreGraphics
import Foundation

public enum Surface: Equatable, Sendable {
    case idle, pill, music, settings
    case tasks(Int)
    /// Expanded view listing quiet alerts that have not been opened yet.
    case inbox(Int)
    /// Collapsed island with a quiet unread indicator on its right edge.
    case unread(pill: Bool)
    /// Transient interrupt capsule. Notched displays need a second row below the camera housing.
    case alert(notch: Bool)

    public var expanded: Bool {
        switch self {
        case .music, .settings, .tasks, .inbox: true
        case .idle, .pill, .unread, .alert: false
        }
    }
    public var isAlert: Bool { if case .alert = self { true } else { false } }
    public var size: CGSize {
        switch self {
        case .idle: CGSize(width: 184, height: 31)
        case .pill: CGSize(width: 236, height: 32)
        case .unread: CGSize(width: 264, height: 32)
        case .alert(let notch): CGSize(width: 420, height: notch ? 72 : 36)
        case .music, .tasks, .settings, .inbox: CGSize(width: 572, height: 172)
        }
    }
    public var ear: CGFloat { expanded ? 10 : 6 }
    public var corner: CGFloat {
        switch self {
        case .alert(let notch): notch ? 22 : 18
        case .pill, .unread: 14
        case .idle: 11
        default: 30
        }
    }

    public func frame(on screen: CGRect) -> CGRect {
        CGRect(
            x: screen.midX - size.width / 2, y: screen.maxY - size.height,
            width: size.width, height: size.height)
    }
}
