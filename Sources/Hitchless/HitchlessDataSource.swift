import SwiftUI
import UIKit

/// A diffable data source that calculates the layout of the next cells in the background.
/// Works with any of Apple's layouts, and with `HitchlessListCollectionViewLayout`.
public final class HitchlessDataSource<Section: Hashable & Sendable>:
    UICollectionViewDiffableDataSource<Section, AnyHitchlessItem>, HitchlessListSource {
    private let cells: CellFactory
    let cache: FramesCache
    private let hostings = HostingCells()
    private weak var collectionView: UICollectionView?
    /// `nil` when the app uses another layout.
    private var listLayout: HitchlessListCollectionViewLayout? {
        collectionView?.collectionViewLayout as? HitchlessListCollectionViewLayout
    }

    public init(collectionView: UICollectionView) {
        let cells = CellFactory()
        let cache = FramesCache(collectionView: collectionView)
        self.cells = cells
        self.cache = cache
        self.collectionView = collectionView
        super.init(collectionView: collectionView) { collectionView, indexPath, item in
            cache.calculateInBackground()
            return cells.makeCell(for: item, at: indexPath, in: collectionView)
        }
        cache.itemAt = { [weak self] in self?.itemIdentifier(for: $0) }
        cache.onFinish = { [weak self] in self?.listLayout?.heightsChanged() }
        hostings.onHeightChange = { [weak self] in self?.listLayout?.heightsChanged(of: $0) }
    }

    // MARK: - Cells

    /// Uses a type of cell for its type of item.
    /// - Parameter configure: Sets what does not change the layout, such as button actions. Called before the cell shows the item.
    public func register<Item, Cell: HitchlessCell<Item>>(
        _: Cell.Type, configure: @escaping (Cell, IndexPath, Item) -> Void = { _, _, _ in }
    ) {
        register(UICollectionView.CellRegistration<Cell, Item> { [cache] cell, indexPath, item in
            configure(cell, indexPath, item)
            cell.item = item
            cell.framesProvider = { [weak cache] in cache?.frames(of: $0, in: $1) ?? $0.frames(in: $1) }
            if let environment = cache.environment(at: indexPath) {
                cell.update(in: environment)
            }
        })
    }

    /// Uses an ordinary cell, such as one with Auto Layout or `UIHostingConfiguration`, for its type of item.
    /// The cell measures itself on the main thread.
    public func register<Cell, Item>(_ registration: UICollectionView.CellRegistration<Cell, Item>) {
        cells.make[ObjectIdentifier(Item.self)] = { collectionView, indexPath, item in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: item.content as? Item)
        }
    }

    /// Shows a SwiftUI view for its type of item. Keeps state, such as text being typed, while the cell is off screen.
    /// Every view stays in memory, so use it for a few cells such as a profile or a search field.
    /// - Parameter parent: The view controller that hosts the views. Its `view` must contain the collection view.
    public func register<Item: Identifiable & Equatable & Sendable>(
        _: Item.Type, in parent: UIViewController, @ViewBuilder content: @escaping (Item) -> some View
    ) where Item.ID: Sendable {
        let registration = UICollectionView.CellRegistration<HitchlessHostingCollectionViewCell, AnyHitchlessItem> {
            [hostings] cell, _, item in
            hostings.controller(for: item)?.attach(to: cell)
        }
        hostings.register(Item.self, in: parent) { item in
            (item.content as? Item).map { AnyView(content($0)) } ?? AnyView(EmptyView())
        }
        cells.make[ObjectIdentifier(Item.self)] = { collectionView, indexPath, item in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: item)
        }
    }

    /// Asks for the SwiftUI views again. Call it when something they show is not part of their items.
    /// - Parameters:
    ///   - environment: The environment of the SwiftUI screen that contains the collection view. `nil` keeps the current one.
    ///   - transaction: How to animate the changes inside the views.
    public func updateSwiftUIViews(environment: EnvironmentValues? = nil, transaction: Transaction = .init()) {
        hostings.updateAll(environment: environment, transaction: transaction)
    }

    /// The layout of a cell, for example to load the images of cells that are about to appear.
    public func frames<Item: HitchlessItem>(of item: Item, at indexPath: IndexPath) -> Item.Frames? {
        cache.environment(at: indexPath).map { cache.frames(of: item, in: $0) }
    }

    // MARK: - Applying snapshots

    /// Also updates the cells whose content changed, so the app does not have to call `reconfigureItems`.
    override public func apply(
        _ snapshot: HitchlessSnapshot<Section>, animatingDifferences: Bool = true, completion: (() -> Void)? = nil
    ) {
        let list = listLayout == nil ? nil : collectionView
        // Rows keep their place on screen, so the places before the change have to be up to date.
        list?.layoutIfNeeded()
        listLayout?.needsItems = true
        super.apply(reconfiguringChanges(in: snapshot), animatingDifferences: animatingDifferences) { [hostings] in
            hostings.cleanUpRemoved()
            completion?()
        }
        if let listLayout, listLayout.needsItems {
            // UIKit does not ask the layout again when only the content of rows changed.
            listLayout.invalidateLayout()
        }
        if !animatingDifferences {
            list?.layoutIfNeeded()
        }
        cache.calculateInBackground()
    }

    override public func apply(_ snapshot: HitchlessSnapshot<Section>, animatingDifferences: Bool = true) async {
        await withCheckedContinuation { continuation in
            apply(snapshot, animatingDifferences: animatingDifferences) { continuation.resume() }
        }
    }

    private func reconfiguringChanges(in snapshot: HitchlessSnapshot<Section>) -> HitchlessSnapshot<Section> {
        var snapshot = snapshot
        let old = Set(self.snapshot().itemIdentifiers)
        let items = snapshot.itemIdentifiers
        let new = Set(items)
        cache.keepOnly(new)
        hostings.update(with: new)
        snapshot.reconfigureItems(items.filter { item in
            old.firstIndex(of: item).map { !old[$0].hasSameContent(as: item) } ?? false
        })
        return snapshot
    }

    // MARK: - HitchlessListSource

    var itemsBySection: [[AnyHitchlessItem]] {
        let snapshot = snapshot()
        return snapshot.sectionIdentifiers.map(snapshot.itemIdentifiers)
    }

    func height(of item: AnyHitchlessItem, in environment: HitchlessEnvironment, calculatesNow: Bool) -> CGFloat? {
        hostings.controller(for: item)?.height(for: environment.width)
            ?? cache.height(of: item, in: environment, calculatesNow: calculatesNow)
    }
}

@MainActor
private final class CellFactory {
    var make: [ObjectIdentifier: (UICollectionView, IndexPath, AnyHitchlessItem) -> UICollectionViewCell] = [:]

    func makeCell(for item: AnyHitchlessItem, at indexPath: IndexPath, in collectionView: UICollectionView) -> UICollectionViewCell {
        guard let make = make[item.type] else {
            fatalError("Register a cell for \(type(of: item.content))")
        }
        return make(collectionView, indexPath, item)
    }
}
