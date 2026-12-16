import CoreGraphics
import Foundation

public enum Surface: Equatable, Sendable {
    case idle, pill, music
    case tasks(Int)

    public var expanded: Bool { self != .idle && self != .pill }
    public var size: CGSize {
        switch self {
        case .idle: CGSize(width: 184, height: 31)
        case .pill: CGSize(width: 244, height: 32)
        case .music: CGSize(width: 468, height: 150)
        case .tasks(let count): CGSize(width: 468, height: count == 0 ? 138 : CGFloat(min(224, 72 + count * 34)))
        }
    }
    public var ear: CGFloat { expanded ? 10 : 6 }
    public var corner: CGFloat { expanded ? 24 : self == .pill ? 12 : 11 }

    public func frame(on screen: CGRect) -> CGRect {
        CGRect(
            x: screen.midX - size.width / 2, y: screen.maxY - size.height,
            width: size.width, height: size.height)
    }
}
