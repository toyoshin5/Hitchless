import UIKit

/// The content of one cell. When it changes while the `id` stays the same, the cell is updated in place.
public protocol HitchlessItem: Identifiable, Equatable, Sendable where ID: Sendable {
    associatedtype Frames: HitchlessFrames
    /// Calculates the layout inside the cell. Runs on a background thread, so do not touch views.
    func frames(in environment: HitchlessEnvironment) -> Frames
}

/// The finished layout of one cell, such as the frame of each label and image.
public protocol HitchlessFrames: Sendable {
    /// The height of the whole cell.
    var height: CGFloat { get }
}

/// What the layout inside a cell depends on. Read from the collection view's layout, so the app never passes a width.
public struct HitchlessEnvironment: Hashable, Sendable {
    public let width: CGFloat
    public let textSize: UIContentSizeCategory

    init(width: CGFloat, traits: UITraitCollection) {
        self.width = width
        textSize = traits.preferredContentSizeCategory
    }
}

/// An item of any type in a snapshot. Two of them are the same item when their type and `id` are the same.
public struct AnyHitchlessItem: Hashable, @unchecked Sendable {
    public let content: any Equatable & Sendable
    let type: ObjectIdentifier
    // Created from a Sendable `id`
    private let id: AnyHashable

    public init<Item: Identifiable & Equatable & Sendable>(_ content: Item) where Item.ID: Sendable {
        self.content = content
        id = AnyHashable(content.id)
        type = ObjectIdentifier(Item.self)
    }

    public static func == (left: Self, right: Self) -> Bool {
        left.type == right.type && left.id == right.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(type)
        hasher.combine(id)
    }

    func hasSameContent(as other: Self) -> Bool {
        func isEqual<Item: Equatable>(_ item: Item) -> Bool { item == other.content as? Item }
        return isEqual(content)
    }
}

/// Apple's snapshots, holding items of any type.
public typealias HitchlessSnapshot<Section: Hashable & Sendable> = NSDiffableDataSourceSnapshot<Section, AnyHitchlessItem>
public typealias HitchlessSectionSnapshot = NSDiffableDataSourceSectionSnapshot<AnyHitchlessItem>

public extension NSDiffableDataSourceSnapshot where ItemIdentifierType == AnyHitchlessItem {
    mutating func appendItems<Item: Identifiable & Equatable & Sendable>(
        _ items: [Item], toSection section: SectionIdentifierType? = nil
    ) where Item.ID: Sendable {
        appendItems(items.map { AnyHitchlessItem($0) }, toSection: section)
    }
}
