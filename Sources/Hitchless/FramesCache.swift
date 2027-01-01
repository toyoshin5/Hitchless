import UIKit

/// Calculates frames in the background and keeps them.
@MainActor
final class FramesCache {
    private struct Key: Hashable {
        let item: AnyHitchlessItem
        let environment: HitchlessEnvironment
    }

    private typealias Entries = [Key: any HitchlessFrames]

    /// How many cells are calculated in each direction, and how many at a time.
    private let distance = 90
    private let batch = 30

    var itemAt: (IndexPath) -> AnyHitchlessItem? = { _ in nil }
    /// A batch was calculated in the background.
    var onFinish: () -> Void = {}
    private weak var collectionView: UICollectionView?
    private var entries: Entries = [:]
    /// The width and text size of the collection view that `entries` was calculated for.
    private var environment: HitchlessEnvironment?
    private var calculation: Task<Void, Never>?

    var isCalculating: Bool {
        calculation != nil
    }

    init(collectionView: UICollectionView) {
        self.collectionView = collectionView
    }

    /// The width comes from the layout, which knows it even for cells that are far away.
    func environment(at indexPath: IndexPath) -> HitchlessEnvironment? {
        guard let collectionView, let width = collectionView.layoutAttributesForItem(at: indexPath)?.size.width, width > 0
        else {
            return nil
        }
        return HitchlessEnvironment(width: width, traits: collectionView.traitCollection)
    }

    func frames<Item: HitchlessItem>(of item: Item, in environment: HitchlessEnvironment) -> Item.Frames {
        let key = Key(item: AnyHitchlessItem(item), environment: environment)
        if let frames = finished(key) as? Item.Frames {
            return frames
        }
        // Only for the first screen, and when the list moved faster than the calculation.
        let frames = item.frames(in: environment)
        insert([key: frames])
        return frames
    }

    /// `nil` if the item has no frames, or if they are not calculated yet.
    func height(of item: AnyHitchlessItem, in environment: HitchlessEnvironment, calculatesNow: Bool) -> CGFloat? {
        if calculatesNow, let content = item.content as? any HitchlessItem {
            return frames(of: content, in: environment).height
        }
        return finished(Key(item: item, environment: environment))?.height
    }

    func keepOnly(_ items: Set<AnyHitchlessItem>) {
        entries = entries.filter { items.contains($0.key.item) }
    }

    /// Calculates the cells around the screen that are not calculated yet.
    func calculateInBackground() {
        guard calculation == nil else {
            return
        }
        calculation = Task { [weak self] in
            while let keys = self?.nextKeys(), !keys.isEmpty {
                let results = await Self.calculate(keys)
                self?.insert(results)
                self?.onFinish()
            }
            self?.calculation = nil
        }
    }

    private func finished(_ key: Key) -> (any HitchlessFrames)? {
        // An item keeps its `id` when its content changes.
        guard let index = entries.index(forKey: key), entries[index].key.item.hasSameContent(as: key.item) else {
            return nil
        }
        return entries[index].value
    }

    private func insert(_ results: Entries) {
        if let collectionView {
            let newEnvironment = HitchlessEnvironment(width: collectionView.bounds.width, traits: collectionView.traitCollection)
            if environment != newEnvironment {
                // Otherwise every width of a window that is being resized would stay in memory.
                environment = newEnvironment
                entries = [:]
            }
        }
        for (key, frames) in results {
            // Replace the key too, because it holds the content.
            entries[key] = nil
            entries[key] = frames
        }
    }

    private func nextKeys() -> [Key] {
        let center = collectionView?.indexPathsForVisibleItems.min() ?? [0, 0]
        var keys: [Key] = []
        for step in [1, -1] {
            for indexPath in sequence(first: center, next: { self.neighbor(of: $0, step: step) }).prefix(distance) {
                guard let item = itemAt(indexPath), item.content is any HitchlessItem,
                      let environment = environment(at: indexPath)
                else {
                    continue
                }
                let key = Key(item: item, environment: environment)
                if finished(key) == nil {
                    keys.append(key)
                }
                if keys.count == batch {
                    return keys
                }
            }
        }
        return keys
    }

    private func neighbor(of indexPath: IndexPath, step: Int) -> IndexPath? {
        guard let collectionView else {
            return nil
        }
        var (section, item) = (indexPath.section, indexPath.item + step)
        while (0..<collectionView.numberOfSections).contains(section) {
            if (0..<collectionView.numberOfItems(inSection: section)).contains(item) {
                return IndexPath(item: item, section: section)
            }
            section += step
            guard (0..<collectionView.numberOfSections).contains(section) else {
                return nil
            }
            item = step > 0 ? 0 : collectionView.numberOfItems(inSection: section) - 1
        }
        return nil
    }

    @concurrent
    nonisolated private static func calculate(_ keys: [Key]) async -> Entries {
        var results: Entries = [:]
        for key in keys {
            results[key] = (key.item.content as? any HitchlessItem)?.frames(in: key.environment)
        }
        return results
    }
}
