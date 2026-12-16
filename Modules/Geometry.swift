import CoreGraphics
import Foundation

public enum Surface: Equatable, Sendable {
    case idle, pill, music, settings
    case tasks(Int)

    public var expanded: Bool { self != .idle && self != .pill }
    public var size: CGSize {
        switch self {
        case .idle: CGSize(width: 184, height: 31)
        case .pill: CGSize(width: 236, height: 32)
        case .music, .tasks, .settings: CGSize(width: 572, height: 172)
        }
    }
    public var ear: CGFloat { expanded ? 10 : 6 }
    public var corner: CGFloat { expanded ? 30 : self == .pill ? 14 : 11 }

    public func frame(on screen: CGRect) -> CGRect {
        CGRect(
            x: screen.midX - size.width / 2, y: screen.maxY - size.height,
            width: size.width, height: size.height)
    }
}
