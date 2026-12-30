import CoreGraphics

/// One row of the list. `content` decides what it shows, and the other properties decide how it behaves.
/// They work the same for both kinds of `content`.
public struct HitchlessRow<Item: HitchlessItem>: Identifiable, Equatable, Sendable {
    /// What the row shows. The two providers given to `HitchlessDataSource` decide how it looks.
    /// Stored indirectly, so that rows are cheap to move around.
    public indirect enum Content: Equatable, Sendable {
        /// Shown by a UIKit cell from `cellProvider`. Its layout is calculated in advance on a background thread.
        case item(Item)
        /// Shown by a SwiftUI view from `swiftUIProvider`.
        /// Its height is measured on the main thread, so use it for a few rows, such as a profile or a search field.
        /// The `id` must be unique within the list. The row keeps its state, such as text being typed, while the `id` stays the same.
        case swiftUI(id: String)
    }

    /// What the row does at the top of the list. Other rows pass underneath, so give sticky rows a background.
    public enum Sticky: Equatable, Sendable {
        /// Scrolls away.
        case none
        /// Stops and keeps its height.
        case fixed
        /// Stops and shrinks to `minimumHeight`. If it is the first row, it also stretches when the list is pulled down.
        /// With `nil` it never shrinks.
        case flexible(minimumHeight: CGFloat? = nil)
    }

    public enum ID: Hashable, Sendable {
        case item(Item.ID)
        case swiftUI(String)
    }

    public let content: Content
    /// `HitchlessConfiguration.stickyStyle` decides what happens when there are several sticky rows.
    public var sticky: Sticky

    public init(content: Content, sticky: Sticky = .none) {
        self.content = content
        self.sticky = sticky
    }

    public var id: ID {
        switch content {
        case .item(let item): .item(item.id)
        case .swiftUI(let id): .swiftUI(id)
        }
    }
}
