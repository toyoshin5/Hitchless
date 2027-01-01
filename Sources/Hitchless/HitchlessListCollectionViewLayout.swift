import UIKit

/// What the list needs to know about its rows.
@MainActor
protocol HitchlessListSource: AnyObject {
    var itemsBySection: [[AnyHitchlessItem]] { get }

    /// The height of a row, or `nil` if only its cell can tell.
    /// - Parameter calculatesNow: Whether to calculate the height if that has not been done in the background yet.
    func height(of item: AnyHitchlessItem, in environment: HitchlessEnvironment, calculatesNow: Bool) -> CGFloat?
}

/// Stacks rows, and decides where the list has to be scrolled to so that they stay in place.
/// Rows on screen always have exact heights. The others are estimated until their calculation is done.
final class HitchlessListCollectionViewLayout: UICollectionViewLayout {
    typealias Row = HitchlessListRows.Row

    /// A row that keeps its place on screen, `minY` below the scroll position.
    private struct Anchor {
        let index: Int
        let minY: CGFloat
    }

    /// The rows and their places at one moment.
    private struct Snapshot {
        let rows: HitchlessListRows
        let indexes: [AnyHitchlessItem: Int]
        let stickySpans: [Int: HitchlessListRows.Span]
        /// The part that is on screen.
        let minY: CGFloat
        let maxY: CGFloat

        func span(of index: Int) -> HitchlessListRows.Span {
            stickySpans[index] ?? rows.span(of: index)
        }
    }

    /// The height a row is given before it was ever measured.
    private let estimatedHeight: CGFloat = 200
    /// How many rows above and below the screen take the heights that were calculated in the background.
    private let knownHeightDistance = 100

    weak var source: HitchlessListSource?
    var stickyStyle = HitchlessListCollectionView.StickyStyle.nearest {
        didSet { invalidateLayout(ifChanged: stickyStyle != oldValue) }
    }
    var stickyProvider: (AnyHitchlessItem) -> HitchlessListCollectionView.Sticky = { _ in .none } {
        didSet { invalidateLayout() }
    }
    var initialItem: AnyHitchlessItem? {
        didSet { invalidateLayout(ifChanged: initialItem != oldValue) }
    }
    /// The height that is not covered by bars.
    var visibleHeight: CGFloat = 0 {
        didSet { invalidateLayout(ifChanged: visibleHeight != oldValue) }
    }
    /// Where sticky rows stop, measured from the scroll position.
    var stickyTop: CGFloat = 0 {
        didSet { invalidateLayout(ifChanged: stickyTop != oldValue) }
    }
    /// The row to keep at the same place on screen when the rows change.
    private var pinnedItem: (matches: (AnyHitchlessItem) -> Bool, minY: CGFloat)?

    private var rows = HitchlessListRows()
    /// What the heights were measured for. `nil` until the list has a width.
    private var environment: HitchlessEnvironment?
    /// Whether the rows have to be taken from the data source again.
    var needsItems = true
    private var hasNewHeights = false
    /// Where to scroll to after the rows changed.
    private var newOffset: CGFloat?
    /// The rows before the latest change.
    private var previous: (rows: HitchlessListRows, offset: CGFloat)?
    /// Whether the collection view is in the middle of inserting, deleting or moving rows.
    private var isUpdating = false
    /// The rows before and after a change. Only set while the change is animated.
    private var before: Snapshot?
    private var after: Snapshot?

    /// The horizontal range for rows: the list without side insets and safe areas.
    var rowRange: (x: CGFloat, width: CGFloat) {
        guard let collectionView else {
            return (0, 0)
        }
        let insets = collectionView.adjustedContentInset
        let left = max(insets.left, collectionView.safeAreaInsets.left)
        let right = max(insets.right, collectionView.safeAreaInsets.right)
        return (left - insets.left, max(0, collectionView.bounds.width - left - right))
    }

    var stickyHeight: CGFloat {
        rows.stickyHeight(style: stickyStyle)
    }

    // MARK: - Taking rows from the data source

    /// Takes the rows again if they may have changed, and decides where to scroll to.
    private func takeRowsIfNeeded() {
        guard let collectionView, let source else {
            return
        }
        let width = rowRange.width
        let newEnvironment = width > 0 ? HitchlessEnvironment(width: width, traits: collectionView.traitCollection) : nil
        guard needsItems || environment != newEnvironment else {
            return
        }
        let isOpening = rows.rows.isEmpty || environment == nil
        let isResized = environment != newEnvironment
        needsItems = false
        environment = newEnvironment

        let old = rows
        let sections = source.itemsBySection
        let isSameOrder = old.rows.lazy.map(\.item).elementsEqual(sections.joined())
        let oldIndexes = isSameOrder ? [:] : old.indexes
        var index = 0
        rows = HitchlessListRows(sections: sections.map { items in
            items.map { item in
                let oldRow = (isSameOrder ? index : oldIndexes[item]).map { old.rows[$0] }
                index += 1
                return Row(
                    item: item,
                    sticky: stickyProvider(item),
                    height: oldRow?.height ?? estimatedHeight,
                    isMeasured: !isResized && oldRow.map { $0.isMeasured && $0.item.hasSameContent(as: item) } ?? false
                )
            }
        })
        let offset = newOffset ?? collectionView.bounds.minY
        let anchor = isOpening ? openingAnchor : makeAnchor(from: old, offset: offset)
        previous = (old, offset)
        newOffset = measureRows(at: anchor.map { rows.span(of: $0.index).minY - $0.minY } ?? offset, keeping: anchor?.index)
    }

    /// Before each layout pass, measures the rows that just came onto the screen, and takes the heights that were
    /// calculated in the background.
    func updateRows() {
        guard let collectionView, !isUpdating else {
            return
        }
        takeRowsIfNeeded()
        let offset = newOffset ?? collectionView.contentOffset.y
        let edges = rows.edges
        var movedOffset = measureRows(at: offset)
        if hasNewHeights {
            hasNewHeights = false
            let visible = rows.indexes(from: movedOffset, to: movedOffset + collectionView.bounds.height)
            let near = (visible.lowerBound - knownHeightDistance)..<(visible.upperBound + knownHeightDistance)
            let heights = knownHeights(of: near.clamped(to: rows.rows.indices), calculatesNow: false)
            movedOffset += setHeights(heights, offset: movedOffset)
        }
        if newOffset != nil {
            newOffset = nil
            invalidateLayout(with: UICollectionViewLayoutInvalidationContext())
            collectionView.contentSize = collectionViewContentSize
            collectionView.contentOffset.y = clamped(movedOffset)
        } else if rows.edges != edges {
            // Unlike setting the offset, this does not stop a scroll animation.
            let context = UICollectionViewLayoutInvalidationContext()
            context.contentOffsetAdjustment.y = movedOffset - offset
            invalidateLayout(with: context)
        }
    }

    /// The heights of some rows were calculated.
    /// - Parameter item: A row whose height changed without a change of its content.
    func heightsChanged(of item: AnyHitchlessItem? = nil) {
        if let item, let index = rows.rows.firstIndex(where: { $0.item == item }) {
            rows.markAsResized(index)
        }
        hasNewHeights = true
        collectionView?.setNeedsLayout()
    }

    // MARK: - Measuring rows

    /// Measures the rows on screen that are not measured yet.
    /// - Parameter index: The row that keeps its place on screen. `nil` chooses one.
    /// - Returns: Where to scroll to so that the rows stay in place.
    private func measureRows(at offset: CGFloat, keeping index: Int? = nil) -> CGFloat {
        guard let collectionView else {
            return offset
        }
        var offset = offset
        while true {
            // Measuring one row can bring others onto the screen.
            let shown = spans(from: offset, to: offset + collectionView.bounds.height, offset: offset).keys
            let heights = knownHeights(of: shown, calculatesNow: true)
            guard !heights.isEmpty else {
                return offset
            }
            offset += setHeights(heights, offset: offset, keeping: index)
        }
    }

    /// The heights of those of the given rows that are not measured yet.
    private func knownHeights(of indexes: some Sequence<Int>, calculatesNow: Bool) -> [Int: CGFloat] {
        guard let environment, let source else {
            return [:]
        }
        return indexes.reduce(into: [:]) { heights, index in
            if !rows.rows[index].isMeasured {
                heights[index] = source.height(of: rows.rows[index].item, in: environment, calculatesNow: calculatesNow)
            }
        }
    }

    /// - Returns: How far the row that keeps its place on screen moved.
    private func setHeights(_ heights: [Int: CGFloat], offset: CGFloat, keeping index: Int? = nil) -> CGFloat {
        let kept = index ?? keptIndex(at: offset)
        let minY = kept.map { rows.span(of: $0).minY }
        rows.setHeights(heights)
        return (kept.map { rows.span(of: $0).minY } ?? 0) - (minY ?? 0)
    }

    /// The row that stays in place when heights change. Rows that were estimated grow or shrink away from it.
    private func keptIndex(at offset: CGFloat) -> Int? {
        guard let collectionView else {
            return nil
        }
        let visible = rows.indexes(from: offset + stickyTop, to: offset + collectionView.bounds.height)
        let isAtTop = offset + stickyTop <= 0
        return (isAtTop ? nil : visible.first { rows.rows[$0].isMeasured || rows.rows[$0].isResized }) ?? visible.first
    }

    // MARK: - Keeping the scroll position

    private var openingAnchor: Anchor? {
        initialItem.flatMap(rows.index).map { Anchor(index: $0, minY: stickyTop) }
    }

    /// The pinned row, the initial row, or else the top visible row.
    private func makeAnchor(from old: HitchlessListRows, offset: CGFloat) -> Anchor? {
        if let pinnedItem, let index = rows.rows.firstIndex(where: { pinnedItem.matches($0.item) }) {
            return Anchor(index: index, minY: pinnedItem.minY)
        }
        let visible = old.indexes(from: offset + stickyTop, to: offset + (collectionView?.bounds.height ?? 0))
        func anchor(_ oldIndex: Int) -> Anchor? {
            rows.index(of: old.rows[oldIndex].item).map {
                Anchor(index: $0, minY: old.span(of: oldIndex).minY - offset)
            }
        }
        if let index = initialItem.flatMap(old.index), visible.contains(index), let anchor = anchor(index) {
            return anchor
        }
        // At the top of the list, stay there so that new rows are visible.
        return offset + stickyTop > 0 ? visible.lazy.compactMap(anchor).first : nil
    }

    func pinItem(where matches: @escaping (AnyHitchlessItem) -> Bool) {
        guard let bounds = collectionView?.bounds else {
            return
        }
        pinnedItem = spans(from: bounds.minY, to: bounds.maxY, offset: bounds.minY).first {
            matches(rows.rows[$0.key].item)
        }.map { (matches, $0.value.minY - bounds.minY) }
    }

    func unpinItem() {
        pinnedItem = nil
    }

    /// The nearest position the list can be scrolled to.
    private func clamped(_ offset: CGFloat) -> CGFloat {
        guard let collectionView else {
            return offset
        }
        let insets = collectionView.adjustedContentInset
        let maxY = collectionViewContentSize.height + insets.bottom - collectionView.bounds.height
        return max(-insets.top, min(offset, maxY))
    }

    override func targetContentOffset(forProposedContentOffset proposed: CGPoint) -> CGPoint {
        CGPoint(x: proposed.x, y: clamped(newOffset ?? proposed.y))
    }

    // MARK: - Placing rows

    override class var layoutAttributesClass: AnyClass {
        HitchlessListLayoutAttributes.self
    }

    override func prepare() {
        super.prepare()
        takeRowsIfNeeded()
    }

    override var collectionViewContentSize: CGSize {
        // Together with the insets this is exactly the width of the list, so it never scrolls sideways.
        let width = collectionView.map { $0.bounds.width - $0.adjustedContentInset.left - $0.adjustedContentInset.right }
        let height = rows.contentHeight(
            visibleHeight: visibleHeight, initialIndex: initialItem.flatMap(rows.index), style: stickyStyle
        )
        return CGSize(width: max(0, width ?? 0), height: height)
    }

    /// The places of the rows that are at least partly inside a vertical range.
    private func spans(from minY: CGFloat, to maxY: CGFloat, offset: CGFloat) -> [Int: HitchlessListRows.Span] {
        let sticky = stickySpans(offset: offset)
        var spans = sticky.filter { $0.value.maxY > minY && $0.value.minY < maxY }
        for index in rows.indexes(from: minY, to: maxY) where sticky[index] == nil {
            spans[index] = rows.span(of: index)
        }
        return spans
    }

    private func stickySpans(offset: CGFloat) -> [Int: HitchlessListRows.Span] {
        rows.stickySpans(top: offset + stickyTop, style: stickyStyle)
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        let offset = collectionView?.contentOffset.y ?? 0
        return spans(from: rect.minY, to: rect.maxY, offset: offset).map {
            attributes(at: rows.indexPath(of: $0.key), row: rows.rows[$0.key], span: $0.value)
        }
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard let collectionView, let index = rows.index(of: indexPath) else {
            return nil
        }
        let row = rows.rows[index]
        let stuck = row.sticky == .none ? nil : stickySpans(offset: collectionView.contentOffset.y)[index]
        return attributes(at: indexPath, row: row, span: stuck ?? rows.span(of: index))
    }

    private func attributes(
        at indexPath: IndexPath, row: Row, span: HitchlessListRows.Span
    ) -> UICollectionViewLayoutAttributes {
        let attributes = HitchlessListLayoutAttributes(forCellWith: indexPath)
        let range = rowRange
        attributes.frame = CGRect(x: range.x, y: span.minY, width: range.width, height: span.height)
        attributes.zIndex = row.sticky == .none ? 0 : 1
        attributes.stretch = span.height - row.height
        return attributes
    }

    // MARK: - Invalidating

    override func invalidateLayout(with context: UICollectionViewLayoutInvalidationContext) {
        needsItems = needsItems || context.invalidateEverything || context.invalidateDataSourceCounts
        super.invalidateLayout(with: context)
    }

    private func invalidateLayout(ifChanged isChanged: Bool) {
        if isChanged {
            invalidateLayout()
        }
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        guard let bounds = collectionView?.bounds, newBounds.width == bounds.width else {
            return true
        }
        return stickySpans(offset: newBounds.minY) != stickySpans(offset: bounds.minY)
    }

    override func invalidationContext(
        forBoundsChange newBounds: CGRect
    ) -> UICollectionViewLayoutInvalidationContext {
        let context = super.invalidationContext(forBoundsChange: newBounds)
        if let bounds = collectionView?.bounds, newBounds.width == bounds.width {
            // When the list only scrolled, place nothing again except the sticky rows.
            let old = stickySpans(offset: bounds.minY)
            let moved = stickySpans(offset: newBounds.minY).filter { old[$0.key] != $0.value }
            context.invalidateItems(at: moved.keys.map(rows.indexPath))
        }
        return context
    }

    /// For cells that measure themselves. They return the full height also while the row is shrunk.
    override func shouldInvalidateLayout(
        forPreferredLayoutAttributes preferred: UICollectionViewLayoutAttributes,
        withOriginalAttributes original: UICollectionViewLayoutAttributes
    ) -> Bool {
        guard let index = rows.index(of: preferred.indexPath) else {
            return false
        }
        let row = rows.rows[index]
        // UIKit rounds the preferred height to whole pixels, so a small difference is no change.
        let isResized = abs(preferred.size.height - original.size.height) > 0.5
        return !row.isMeasured || isResized && abs(preferred.size.height - row.height) > 0.5
    }

    override func invalidationContext(
        forPreferredLayoutAttributes preferred: UICollectionViewLayoutAttributes,
        withOriginalAttributes original: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutInvalidationContext {
        let context = super.invalidationContext(forPreferredLayoutAttributes: preferred, withOriginalAttributes: original)
        if let collectionView, let index = rows.index(of: preferred.indexPath) {
            let moved = setHeights([index: preferred.size.height], offset: collectionView.contentOffset.y)
            context.contentOffsetAdjustment.y = moved
        }
        return context
    }

    // MARK: - Animating changes

    private func makeSnapshot(of rows: HitchlessListRows, offset: CGFloat) -> Snapshot {
        Snapshot(
            rows: rows,
            indexes: rows.indexes,
            stickySpans: rows.stickySpans(top: offset + stickyTop, style: stickyStyle),
            minY: offset,
            maxY: offset + (collectionView?.bounds.height ?? 0)
        )
    }

    override func prepare(forCollectionViewUpdates updateItems: [UICollectionViewUpdateItem]) {
        super.prepare(forCollectionViewUpdates: updateItems)
        isUpdating = true
        if let previous, let newOffset, !updateItems.isEmpty, UIView.areAnimationsEnabled {
            before = makeSnapshot(of: previous.rows, offset: previous.offset)
            after = makeSnapshot(of: rows, offset: clamped(newOffset))
        }
        previous = nil
    }

    override func finalizeCollectionViewUpdates() {
        super.finalizeCollectionViewUpdates()
        isUpdating = false
        if before != nil {
            // The collection view is already moving there.
            newOffset = nil
        }
        before = nil
        after = nil
    }

    /// A row that was already there moves from its old place. A new row fades in where it belongs.
    override func initialLayoutAttributesForAppearingItem(
        at indexPath: IndexPath
    ) -> UICollectionViewLayoutAttributes? {
        guard let before, let after else {
            return super.initialLayoutAttributesForAppearingItem(at: indexPath)
        }
        return attributes(at: indexPath, shownIn: after, hiddenIn: before)
    }

    /// A row that leaves the screen moves to its new place. A removed row fades out where it was.
    override func finalLayoutAttributesForDisappearingItem(
        at indexPath: IndexPath
    ) -> UICollectionViewLayoutAttributes? {
        guard let before, let after else {
            return super.finalLayoutAttributesForDisappearingItem(at: indexPath)
        }
        return attributes(at: indexPath, shownIn: before, hiddenIn: after)
    }

    /// Where a row that enters the screen starts, or where a row that leaves the screen goes.
    /// Rows keep their order and start just outside the screen, so that distant rows do not flash past.
    private func attributes(
        at indexPath: IndexPath, shownIn shown: Snapshot, hiddenIn hidden: Snapshot
    ) -> UICollectionViewLayoutAttributes? {
        guard let index = shown.rows.index(of: indexPath) else {
            return nil
        }
        let row = shown.rows.rows[index]
        let span = shown.span(of: index)
        let attributes = attributes(at: indexPath, row: row, span: span)
        guard let hiddenIndex = hidden.indexes[row.item] else {
            attributes.alpha = 0
            return attributes
        }
        let highest = hidden.minY - max(0, shown.maxY - span.minY)
        let lowest = hidden.maxY + max(0, span.minY - shown.minY)
        attributes.frame.origin.y = min(max(hidden.span(of: hiddenIndex).minY, highest), lowest)
        return attributes
    }
}

/// The place of a row, and how far it has shrunk or stretched.
final class HitchlessListLayoutAttributes: UICollectionViewLayoutAttributes {
    // `isEqual` is declared as callable from any thread, so isolation is turned off. Only the main thread uses this.
    nonisolated(unsafe) var stretch: CGFloat = 0

    override func copy(with zone: NSZone? = nil) -> Any {
        let copy = super.copy(with: zone)
        (copy as? HitchlessListLayoutAttributes)?.stretch = stretch
        return copy
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? HitchlessListLayoutAttributes, other.stretch == stretch else {
            return false
        }
        return super.isEqual(object)
    }
}
