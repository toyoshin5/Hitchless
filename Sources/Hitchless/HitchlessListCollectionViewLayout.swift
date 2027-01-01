import UIKit

/// What the list needs to know about its rows.
@MainActor
protocol HitchlessListSource: AnyObject {
    var itemsBySection: [[AnyHitchlessItem]] { get }

    /// The height of a row, or `nil` if only its cell can tell.
    /// - Parameter calculatesNow: Whether to calculate the height if that has not been done in the background yet.
    func height(of item: AnyHitchlessItem, in environment: HitchlessEnvironment, calculatesNow: Bool) -> CGFloat?
}

/// A layout for one column: rows that stick, headers that shrink, and a scroll position that stays put.
/// Needs `HitchlessDataSource`. For any other arrangement, use one of Apple's layouts instead.
///
/// Rows on screen always have exact heights. The others are estimated until they were calculated in the background.
///
/// - Set `alwaysBounceVertical` to `true`. Otherwise UIKit insets the list for the safe area only once it can scroll.
/// - Call `invalidateLayout()` after you change the top, left or right `contentInset` while the list is shown.
public final class HitchlessListCollectionViewLayout: UICollectionViewLayout {
    /// What a row does at the top of the list. Other rows pass underneath, so give sticky rows a background.
    public enum Sticky: Equatable, Sendable {
        /// Scrolls away.
        case none
        /// Stops and keeps its height.
        case fixed
        /// Stops and shrinks to `minimumHeight`. If it is the first row, it also stretches when the list is pulled down.
        /// With `nil` it never shrinks.
        case flexible(minimumHeight: CGFloat? = nil)
    }

    /// What happens when there are several sticky rows.
    public enum StickyStyle: Sendable {
        /// Pile up from the top. Rows that stopped earlier stay.
        case stacked
        /// Only the nearest row stops. The next one pushes it away.
        case nearest
    }

    typealias Row = HitchlessListRows.Row

    /// A row that keeps its place on screen, `minY` below the scroll position.
    private struct Anchor {
        let index: Int
        let minY: CGFloat
    }

    private struct PinnedItem {
        let matches: (AnyHitchlessItem) -> Bool
        let minY: CGFloat
        /// Where the latest change left the row, without sticking. If it is elsewhere now, the list was scrolled.
        var place: CGFloat?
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

    private var rows = HitchlessListRows()
    /// What the heights were measured for. `nil` until the list has a width.
    private var environment: HitchlessEnvironment?
    /// The size and the insets the rows were placed for.
    private var size = CGSize.zero
    private var insets = UIEdgeInsets.zero
    /// Whether the rows have to be taken from the data source again.
    var needsItems = true
    private var hasNewHeights = false
    /// Whether UIKit is about to insert, delete or move rows.
    private var isUpdateComing = false
    private var pinnedItem: PinnedItem?
    /// The latest change of the rows, until UIKit has scrolled and animated it.
    private var change: (oldRows: HitchlessListRows, oldOffset: CGFloat, newOffset: CGFloat)?
    /// Whether the collection view is in the middle of inserting, deleting or moving rows.
    private var isUpdating = false
    /// The rows before and after a change. Only set while the change is animated.
    private var before: Snapshot?
    private var after: Snapshot?

    // MARK: - Settings

    /// Decides what each row does at the top of the list. Asked again with every snapshot.
    public var stickyProvider: (AnyHitchlessItem) -> Sticky = { _ in .none } {
        didSet { invalidateLayout() }
    }

    public var stickyStyle = StickyStyle.nearest {
        didSet { invalidateLayout(with: InvalidationContext()) }
    }

    /// The row to show at the top when the list opens. While visible, it stays in place when rows are added above.
    /// `nil` starts from the first row.
    public var initialItem: AnyHitchlessItem? {
        didSet { invalidateLayout(with: InvalidationContext()) }
    }

    /// The width of every row: the list without side insets and safe areas.
    public var rowWidth: CGFloat {
        collectionView.map { rowRange(in: $0.bounds).width } ?? 0
    }

    /// The height covered at the top once every sticky row has stopped. Use it to scroll to a row without hiding it.
    public var stickyHeight: CGFloat {
        rows.stickyHeight(style: stickyStyle)
    }

    /// Keeps a visible row at the same place on screen when the rows change. A sticky row stays where it is stuck.
    /// Ends when the list is scrolled.
    /// - Parameter matches: Finds the same row before and after the change.
    public func pinItem(where matches: @escaping (AnyHitchlessItem) -> Bool) {
        guard let bounds = collectionView?.bounds else {
            return
        }
        pinnedItem = spans(from: bounds.minY, to: bounds.maxY, offset: bounds.minY).first {
            matches(rows.rows[$0.key].item)
        }.map { PinnedItem(matches: matches, minY: $0.value.minY - bounds.minY) }
    }

    // MARK: - Taking rows from the data source

    private var source: HitchlessListSource? {
        collectionView?.dataSource as? HitchlessListSource
    }

    /// Takes the rows again if they may have changed.
    /// - Parameter bounds: The bounds the list has, or is about to have.
    /// - Returns: Where to scroll to so that the rows stay in place. `nil` if nothing changed.
    private func takeRowsIfNeeded(in bounds: CGRect) -> CGFloat? {
        guard let collectionView, let source else {
            return nil
        }
        let width = rowRange(in: bounds).width
        let newEnvironment = width > 0 ? HitchlessEnvironment(width: width, traits: collectionView.traitCollection) : nil
        guard needsItems || environment != newEnvironment else {
            return nil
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
        let anchor = isOpening ? openingAnchor : makeAnchor(from: old, in: bounds)
        let offset = anchor.map { rows.span(of: $0.index).minY - $0.minY } ?? bounds.minY
        let newOffset = clamped(measureRows(at: offset, in: bounds, keeping: anchor?.index), in: bounds)
        if let pinnedItem, let index = anchor?.index, pinnedItem.matches(rows.rows[index].item) {
            self.pinnedItem?.place = rows.span(of: index).minY - newOffset
        }
        return newOffset
    }

    /// Takes changes into account, and measures the rows that come onto the screen.
    /// - Returns: How far to scroll so that the rows stay in place.
    private func updateRows(in bounds: CGRect) -> CGFloat {
        var offset = takeRowsIfNeeded(in: bounds) ?? measureRows(at: bounds.minY, in: bounds)
        if hasNewHeights {
            hasNewHeights = false
            let visible = rows.indexes(from: offset, to: offset + bounds.height)
            let near = (visible.lowerBound - knownHeightDistance)..<(visible.upperBound + knownHeightDistance)
            let heights = knownHeights(of: near.clamped(to: rows.rows.indices), calculatesNow: false)
            offset += setHeights(heights, offset: offset, in: bounds)
        }
        return offset - bounds.minY
    }

    /// The heights of some rows were calculated.
    /// - Parameter item: A row whose height changed without a change of its content.
    func heightsChanged(of item: AnyHitchlessItem? = nil) {
        if let index = item.flatMap(rows.index) {
            rows.markAsResized(index)
        }
        hasNewHeights = true
        guard let collectionView, isSettled(in: collectionView.bounds), !isUpdating else {
            return
        }
        let edges = rows.edges
        let context = InvalidationContext()
        context.contentOffsetAdjustment.y = updateRows(in: collectionView.bounds)
        if rows.edges != edges {
            invalidateLayout(with: context)
        }
    }

    // MARK: - Measuring rows

    /// Measures the rows on screen that are not measured yet.
    /// - Parameter index: The row that keeps its place on screen. `nil` chooses one.
    /// - Returns: Where to scroll to so that the rows stay in place.
    private func measureRows(at offset: CGFloat, in bounds: CGRect, keeping index: Int? = nil) -> CGFloat {
        var offset = offset
        while true {
            // Measuring one row can bring others onto the screen.
            let shown = spans(from: offset, to: offset + bounds.height, offset: offset).keys
            let heights = knownHeights(of: shown, calculatesNow: true)
            guard !heights.isEmpty else {
                return offset
            }
            offset += setHeights(heights, offset: offset, in: bounds, keeping: index)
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
    private func setHeights(
        _ heights: [Int: CGFloat], offset: CGFloat, in bounds: CGRect, keeping index: Int? = nil
    ) -> CGFloat {
        let kept = index ?? keptIndex(from: offset, to: offset + bounds.height)
        let minY = kept.map { rows.span(of: $0).minY }
        rows.setHeights(heights)
        return (kept.map { rows.span(of: $0).minY } ?? 0) - (minY ?? 0)
    }

    /// The row that stays in place when heights change. Rows that were estimated grow or shrink away from it.
    private func keptIndex(from minY: CGFloat, to maxY: CGFloat) -> Int? {
        let visible = rows.indexes(from: minY + stickyTop, to: maxY)
        let isAtTop = minY + stickyTop <= 0
        return (isAtTop ? nil : visible.first { rows.rows[$0].isMeasured || rows.rows[$0].isResized }) ?? visible.first
    }

    // MARK: - Keeping the scroll position

    private var openingAnchor: Anchor? {
        initialItem.flatMap(rows.index).map { Anchor(index: $0, minY: stickyTop) }
    }

    /// The pinned row, the initial row, or else the top visible row.
    private func makeAnchor(from old: HitchlessListRows, in bounds: CGRect) -> Anchor? {
        if let anchor = pinnedAnchor(from: old, offset: bounds.minY) {
            return anchor
        }
        pinnedItem = nil
        let visible = old.indexes(from: bounds.minY + stickyTop, to: bounds.maxY)
        func anchor(_ oldIndex: Int) -> Anchor? {
            rows.index(of: old.rows[oldIndex].item).map {
                Anchor(index: $0, minY: old.span(of: oldIndex).minY - bounds.minY)
            }
        }
        if let index = initialItem.flatMap(old.index), visible.contains(index), let anchor = anchor(index) {
            return anchor
        }
        // At the top of the list, stay there so that new rows are visible.
        return bounds.minY + stickyTop > 0 ? visible.lazy.compactMap(anchor).first : nil
    }

    private func pinnedAnchor(from old: HitchlessListRows, offset: CGFloat) -> Anchor? {
        guard let pinnedItem, let index = rows.rows.firstIndex(where: { pinnedItem.matches($0.item) }) else {
            return nil
        }
        if let place = pinnedItem.place, let oldIndex = old.rows.firstIndex(where: { pinnedItem.matches($0.item) }),
           abs(old.span(of: oldIndex).minY - offset - place) > 1 {
            return nil
        }
        return Anchor(index: index, minY: pinnedItem.minY)
    }

    /// The nearest position the list can be scrolled to.
    private func clamped(_ offset: CGFloat, in bounds: CGRect) -> CGFloat {
        let insets = collectionView?.adjustedContentInset ?? .zero
        return max(-insets.top, min(offset, contentHeight(in: bounds) + insets.bottom - bounds.height))
    }

    override public func targetContentOffset(forProposedContentOffset proposed: CGPoint) -> CGPoint {
        CGPoint(x: proposed.x, y: change?.newOffset ?? proposed.y)
    }

    // MARK: - Placing rows

    override public class var layoutAttributesClass: AnyClass {
        HitchlessListLayoutAttributes.self
    }

    override public func prepare() {
        super.prepare()
        guard let collectionView else {
            return
        }
        var offset = collectionView.contentOffset
        if size != collectionView.bounds.size || insets != collectionView.adjustedContentInset {
            size = collectionView.bounds.size
            insets = collectionView.adjustedContentInset
            offset.x = -insets.left
        }
        if isUpdateComing {
            isUpdateComing = false
            let oldRows = rows
            change = takeRowsIfNeeded(in: collectionView.bounds).map { (oldRows, offset.y, $0) }
        } else if !isUpdating {
            offset.y += updateRows(in: collectionView.bounds)
        }
        if offset != collectionView.contentOffset {
            collectionView.contentOffset = offset
        }
    }

    /// Where sticky rows stop, measured from the scroll position.
    private var stickyTop: CGFloat {
        collectionView?.adjustedContentInset.top ?? 0
    }

    /// The horizontal range for rows: the list without side insets and safe areas.
    private func rowRange(in bounds: CGRect) -> (x: CGFloat, width: CGFloat) {
        guard let collectionView else {
            return (0, 0)
        }
        let insets = collectionView.adjustedContentInset
        let left = max(insets.left, collectionView.safeAreaInsets.left)
        let right = max(insets.right, collectionView.safeAreaInsets.right)
        return (left - insets.left, max(0, bounds.width - left - right))
    }

    private func contentHeight(in bounds: CGRect) -> CGFloat {
        let insets = collectionView?.adjustedContentInset ?? .zero
        return rows.contentHeight(
            visibleHeight: bounds.height - insets.top - insets.bottom,
            initialIndex: initialItem.flatMap(rows.index),
            style: stickyStyle
        )
    }

    override public var collectionViewContentSize: CGSize {
        guard let collectionView else {
            return .zero
        }
        // Together with the insets this is exactly the width of the list, so it never scrolls sideways.
        let insets = collectionView.adjustedContentInset
        let width = max(0, collectionView.bounds.width - insets.left - insets.right)
        return CGSize(width: width, height: contentHeight(in: collectionView.bounds))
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

    override public func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        let offset = collectionView?.contentOffset.y ?? 0
        return spans(from: rect.minY, to: rect.maxY, offset: offset).map {
            attributes(at: rows.indexPath(of: $0.key), row: rows.rows[$0.key], span: $0.value)
        }
    }

    override public func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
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
        let range = rowRange(in: collectionView?.bounds ?? .zero)
        attributes.frame = CGRect(x: range.x, y: span.minY, width: range.width, height: span.height)
        attributes.zIndex = row.sticky == .none ? 0 : 1
        attributes.stretch = span.height - row.height
        return attributes
    }

    // MARK: - Invalidating

    private final class InvalidationContext: UICollectionViewLayoutInvalidationContext {
        /// The bounds the list is about to have. `nil` if they stay the same.
        var newBounds: CGRect?
    }

    override public class var invalidationContextClass: AnyClass {
        InvalidationContext.self
    }

    /// Whether the rows are placed for the current size and insets. If not, `prepare` places them.
    private func isSettled(in bounds: CGRect) -> Bool {
        !needsItems && bounds.size == size && collectionView?.adjustedContentInset == insets
    }

    override public func invalidateLayout(with context: UICollectionViewLayoutInvalidationContext) {
        needsItems = needsItems || context.invalidateEverything || context.invalidateDataSourceCounts
        isUpdateComing = isUpdateComing || context.invalidateDataSourceCounts && !context.invalidateEverything
        if let collectionView, !isUpdateComing, !isUpdating {
            let newBounds = (context as? InvalidationContext)?.newBounds
            var bounds = newBounds ?? collectionView.bounds
            if isSettled(in: bounds) {
                // Scrolled, or heights arrived. Unlike setting the scroll position, this does not stop a scroll animation.
                let edges = rows.edges
                bounds.origin.y += context.contentOffsetAdjustment.y
                context.contentOffsetAdjustment.y += updateRows(in: bounds)
                if newBounds != nil, rows.edges == edges {
                    // When the list only scrolled, place nothing again except the sticky rows.
                    let old = stickySpans(offset: collectionView.bounds.minY)
                    let moved = stickySpans(offset: bounds.minY).filter { old[$0.key] != $0.value }
                    context.invalidateItems(at: moved.keys.map(rows.indexPath))
                }
            } else if collectionView.contentSize.height > collectionView.bounds.height - insets.top - insets.bottom {
                // Leave room until `prepare`, or UIKit scrolls back when more of the list becomes visible.
                context.contentSizeAdjustment.width = bounds.width - collectionView.bounds.width
                context.contentSizeAdjustment.height += bounds.height
            }
        }
        super.invalidateLayout(with: context)
    }

    override public func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        guard let collectionView else {
            return false
        }
        guard newBounds.size == collectionView.bounds.size else {
            // With `true`, UIKit keeps the middle of the screen in place. `prepare` keeps the top row instead.
            invalidateLayout(with: invalidationContext(forBoundsChange: newBounds))
            return false
        }
        guard collectionView.adjustedContentInset == insets else {
            return true
        }
        let shown = spans(from: newBounds.minY, to: newBounds.maxY, offset: newBounds.minY).keys
        return shown.contains { !rows.rows[$0].isMeasured }
            || stickySpans(offset: newBounds.minY) != stickySpans(offset: collectionView.bounds.minY)
    }

    override public func invalidationContext(
        forBoundsChange newBounds: CGRect
    ) -> UICollectionViewLayoutInvalidationContext {
        let context = super.invalidationContext(forBoundsChange: newBounds)
        (context as? InvalidationContext)?.newBounds = newBounds
        if let bounds = collectionView?.bounds, let bottom = collectionView?.adjustedContentInset.bottom, bottom < insets.bottom {
            // When the bottom inset shrinks, UIKit scrolls back before it asks how tall the content is now.
            context.contentOffsetAdjustment.y = max(0, clamped(bounds.minY, in: newBounds) - newBounds.minY)
        }
        return context
    }

    /// For cells that measure themselves. They return the full height also while the row is shrunk.
    override public func shouldInvalidateLayout(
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

    override public func invalidationContext(
        forPreferredLayoutAttributes preferred: UICollectionViewLayoutAttributes,
        withOriginalAttributes original: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutInvalidationContext {
        let context = super.invalidationContext(forPreferredLayoutAttributes: preferred, withOriginalAttributes: original)
        if let collectionView, let index = rows.index(of: preferred.indexPath) {
            context.contentOffsetAdjustment.y = setHeights(
                [index: preferred.size.height], offset: collectionView.contentOffset.y, in: collectionView.bounds
            )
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

    override public func prepare(forCollectionViewUpdates updateItems: [UICollectionViewUpdateItem]) {
        super.prepare(forCollectionViewUpdates: updateItems)
        isUpdating = true
        if let change, !updateItems.isEmpty, UIView.areAnimationsEnabled {
            before = makeSnapshot(of: change.oldRows, offset: change.oldOffset)
            after = makeSnapshot(of: rows, offset: change.newOffset)
        }
    }

    override public func finalizeCollectionViewUpdates() {
        super.finalizeCollectionViewUpdates()
        isUpdating = false
        change = nil
        before = nil
        after = nil
    }

    /// A row that was already there moves from its old place. A new row fades in where it belongs.
    override public func initialLayoutAttributesForAppearingItem(
        at indexPath: IndexPath
    ) -> UICollectionViewLayoutAttributes? {
        guard let before, let after else {
            return super.initialLayoutAttributesForAppearingItem(at: indexPath)
        }
        return attributes(at: indexPath, shownIn: after, hiddenIn: before)
    }

    /// A row that leaves the screen moves to its new place. A removed row fades out where it was.
    override public func finalLayoutAttributesForDisappearingItem(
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
