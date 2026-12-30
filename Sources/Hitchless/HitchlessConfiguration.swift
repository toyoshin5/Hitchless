import CoreGraphics

/// Settings of one list.
public struct HitchlessConfiguration: Sendable {
    /// What happens when there are several sticky rows.
    public enum StickyStyle: Sendable {
        /// Pile up from the top. Rows that stopped earlier stay.
        case stacked
        /// Only the nearest row stops. The next one pushes it away.
        case nearest
    }

    /// The number of rows to prepare at a time.
    public var pageSize: Int
    /// Prepare the next rows when less than this height is left below.
    public var preparationDistance: CGFloat
    public var stickyStyle: StickyStyle

    public init(
        pageSize: Int = 30,
        preparationDistance: CGFloat = 4200,
        stickyStyle: StickyStyle = .nearest
    ) {
        self.pageSize = pageSize
        self.preparationDistance = preparationDistance
        self.stickyStyle = stickyStyle
    }
}
