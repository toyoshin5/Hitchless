import CoreGraphics

/// The content of one row shown by a UIKit cell. The `id` must be unique within a list.
public protocol HitchlessItem: Identifiable, Equatable, Sendable where ID: Sendable {
    /// What the layout depends on, such as the row width and the fonts.
    associatedtype Metrics: Equatable, Sendable
    associatedtype Frames: HitchlessItemFrames

    /// Whether the height is known and `frames(with:)` returns at once. Such rows appear without waiting for others.
    var showsImmediately: Bool { get }

    /// Calculates the layout inside the row. Runs on a background thread, so do not touch views.
    func frames(with metrics: Metrics) -> Frames
}

public extension HitchlessItem {
    var showsImmediately: Bool { false }
}

/// The calculated layout of one row.
public protocol HitchlessItemFrames: Sendable {
    var rowHeight: CGFloat { get }
}

/// The content of a row and its calculated layout, for the cell to show. Replaced when the content or the metrics change.
public final class HitchlessPreparedItem<Item: HitchlessItem>: Sendable {
    public let item: Item
    public let frames: Item.Frames
    /// The metrics generation it was calculated with.
    let generation: Int

    init(item: Item, metrics: Item.Metrics, generation: Int) {
        self.item = item
        self.generation = generation
        frames = item.frames(with: metrics)
    }
}
