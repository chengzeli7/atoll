import CoreGraphics
import Foundation

/// Horizontal geometry of one task row inside the 490 pt task list.
///
/// Widths are measured by the caller with the same font used to draw the text; this
/// struct only clamps them, drops empty slots and expresses the trailing columns as
/// right-aligned boxes with a fixed compact gap between them.
public struct TaskRowLayout: Equatable, Sendable {
    public static let width: CGFloat = 490
    public static let height: CGFloat = 32
    public static let titleX: CGFloat = 29
    public static let right: CGFloat = 478
    public static let gap: CGFloat = 11
    public static let statusLimit: CGFloat = 92
    public static let sourceLimit: CGFloat = 86
    public static let titleFontSize: CGFloat = 13
    public static let detailFontSize: CGFloat = 11

    public let title: CGRect
    public let source: CGRect?
    public let status: CGRect?

    public init(statusWidth: CGFloat, sourceWidth: CGFloat) {
        let status = Self.clamp(statusWidth, limit: Self.statusLimit)
        let source = Self.clamp(sourceWidth, limit: Self.sourceLimit)
        let statusBox = status > 0 ? CGRect(x: Self.right - status, y: 0, width: status, height: Self.height) : nil
        var sourceBox: CGRect?
        if source > 0 {
            let end = statusBox.map { $0.minX - Self.gap } ?? Self.right
            sourceBox = CGRect(x: end - source, y: 0, width: source, height: Self.height)
        }
        let trailing = [statusBox, sourceBox].compactMap(\.self).map(\.minX).min()
        let titleEnd = trailing.map { $0 - Self.gap } ?? Self.right
        title = CGRect(
            x: Self.titleX, y: 0, width: max(0, titleEnd - Self.titleX), height: Self.height)
        self.source = sourceBox
        self.status = statusBox
    }

    /// Measures `status` and `source` with the supplied text width functions.
    /// Empty text reserves no width and therefore no trailing gap.
    public init(
        status: String, source: String?,
        statusWidth: (String) -> CGFloat, sourceWidth: (String) -> CGFloat
    ) {
        self.init(
            statusWidth: status.isEmpty ? 0 : ceil(statusWidth(status)),
            sourceWidth: source.flatMap { $0.isEmpty ? nil : ceil(sourceWidth($0)) } ?? 0)
    }

    private static func clamp(_ width: CGFloat, limit: CGFloat) -> CGFloat {
        guard width.isFinite, width > 0 else { return 0 }
        return min(ceil(width), limit)
    }
}
