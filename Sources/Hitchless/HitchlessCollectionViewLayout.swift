import UIKit

/// Stacks rows whose heights are already known. Nothing is measured here.
final class HitchlessCollectionViewLayout: UICollectionViewLayout {
    /// A row to place.
    struct Row {
        let id: AnyHashable
        let height: CGFloat
        /// The height that is left after the row stops at the top and shrinks.
        let minimumHeight: CGFloat
        let isSticky: Bool
        /// Whether the row stretches when the list is pulled down, if it is the first row.
        let isFlexible: Bool
    }

    /// The rows and their places at one moment.
    private struct Snapshot {
        let ids: [AnyHashable]
        let frames: [AnyHashable: CGRect]
        /// Rows further down whose heights are not calculated yet.
        let pendingIDs: Set<AnyHashable>
        let bounds: CGRect

        /// The top of a row. Rows that are not calculated yet count as being far below.
        func minY(of id: AnyHashable) -> CGFloat? {
            frames[id]?.minY ?? (pendingIDs.contains(id) ? .greatestFiniteMagnitude : nil)
        }
    }

    private let configuration: HitchlessConfiguration

    /// The height that is not covered by bars.
    var visibleHeight: CGFloat = 0 {
        didSet { invalidateLayout(ifChanged: visibleHeight != oldValue) }
    }
    /// Where sticky rows stop, measured from the scroll position.
    var stickyTop: CGFloat = 0 {
        didSet { invalidateLayout(ifChanged: stickyTop != oldValue) }
    }
    /// The row that keeps its place on screen, `minY` below the scroll position, when rows above it are added or removed.
    var anchor: (row: Int, minY: CGFloat)?

    private var rows: [Row] = []
    /// The top of each row, followed by the bottom of the last one.
    private var edges: [CGFloat] = [0]
    private var stickyRows: [Int] = []
    /// The row to show at the top when the list opens.
    private var initialRow = 0
    /// The rows that replace the current ones in the next `prepare()`.
    private var newRows: (rows: [Row], initialRow: Int)?
    private var pendingIDs: any Sequence<AnyHashable> = []
    /// The rows before and after a change. Only set while the change is animated.
    private var before: Snapshot?
    private var after: Snapshot?

    init(configuration: HitchlessConfiguration) {
        self.configuration = configuration
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The horizontal range for rows: the list without side insets and safe areas.
    func rowRange(in view: UIScrollView) -> (x: CGFloat, width: CGFloat) {
        let insets = view.adjustedContentInset
        let left = max(insets.left, view.safeAreaInsets.left)
        let right = max(insets.right, view.safeAreaInsets.right)
        return (left - insets.left, max(0, view.bounds.width - left - right))
    }

    /// The place of a row before it sticks.
    func rowFrame(at row: Int) -> CGRect? {
        guard let collectionView, rows.indices.contains(row) else {
            return nil
        }
        let range = rowRange(in: collectionView)
        return CGRect(x: range.x, y: edges[row], width: range.width, height: edges[row + 1] - edges[row])
    }

    /// The rows that are at least partly inside a vertical range.
    func rows(from minY: CGFloat, to maxY: CGFloat) -> Range<Int> {
        let first = firstRow { edges[$0 + 1] > minY }
        let end = firstRow { edges[$0] >= maxY }
        return first..<max(first, end)
    }

    /// The first row that meets a condition. Rows are in order from top to bottom, so this is a binary search.
    private func firstRow(where isMatch: (Int) -> Bool) -> Int {
        var low = 0
        var high = rows.count
        while low < high {
            let middle = (low + high) / 2
            if isMatch(middle) {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return low
    }

    // MARK: - UICollectionViewLayout

    override class var layoutAttributesClass: AnyClass {
        HitchlessLayoutAttributes.self
    }

    override func prepare() {
        super.prepare()
        guard let collectionView, let newRows else {
            return
        }
        // When this is called before the rows are replaced, keep using the previous heights.
        let count = collectionView.numberOfSections > 0 ? collectionView.numberOfItems(inSection: 0) : 0
        guard count == newRows.rows.count else {
            return
        }
        rows = newRows.rows
        initialRow = newRows.initialRow
        self.newRows = nil
        stickyRows = rows.indices.filter { rows[$0].isSticky }
        edges = rows.reduce(into: [0]) { $0.append($0[$0.count - 1] + $1.height) }
    }

    override var collectionViewContentSize: CGSize {
        // Even with few rows below, leave room to bring the initial row to the top, to shrink flexible rows completely,
        // and to stop every stacked row.
        var scrollable = [edges[initialRow]] + stickyRows.filter { rows[$0].minimumHeight < rows[$0].height }.map {
            edges[$0 + 1] - rows[$0].minimumHeight
        }
        if configuration.stickyStyle == .stacked, let last = stickyRows.last {
            scrollable.append(edges[last] - stickyRows.dropLast().reduce(0) { $0 + rows[$1].minimumHeight })
        }
        // Together with the insets this is exactly the width of the list, so it never scrolls sideways.
        let width = collectionView.map { $0.bounds.width - $0.adjustedContentInset.left - $0.adjustedContentInset.right }
        return CGSize(
            width: max(0, width ?? 0),
            height: max(edges[rows.count], (scrollable.max() ?? 0) + visibleHeight)
        )
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        let sticky = collectionView.map { stickyFrames(offset: $0.contentOffset.y) } ?? [:]
        let flowing = rows(from: rect.minY, to: rect.maxY).filter { sticky[$0] == nil }
        let shown = flowing + sticky.filter { $0.value.intersects(rect) }.keys.sorted()
        return shown.compactMap { row in
            (sticky[row] ?? rowFrame(at: row)).map { attributes(at: IndexPath(item: row, section: 0), frame: $0) }
        }
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        let sticky = collectionView.flatMap { stickyFrames(offset: $0.contentOffset.y)[indexPath.item] }
        return (sticky ?? rowFrame(at: indexPath.item)).map { attributes(at: indexPath, frame: $0) }
    }

    private func attributes(at indexPath: IndexPath, frame: CGRect) -> UICollectionViewLayoutAttributes {
        let attributes = HitchlessLayoutAttributes(forCellWith: indexPath)
        attributes.frame = frame
        // During a change, the index of a disappearing row may not exist in the current rows.
        if rows.indices.contains(indexPath.item), rows[indexPath.item].isSticky {
            attributes.zIndex = 1
            attributes.stretch = frame.height - rows[indexPath.item].height
        }
        return attributes
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        guard let bounds = collectionView?.bounds, newBounds.width == bounds.width else {
            return true
        }
        return stickyFrames(offset: newBounds.minY) != stickyFrames(offset: bounds.minY)
    }

    override func invalidationContext(
        forBoundsChange newBounds: CGRect
    ) -> UICollectionViewLayoutInvalidationContext {
        let context = super.invalidationContext(forBoundsChange: newBounds)
        if let bounds = collectionView?.bounds, newBounds.width == bounds.width {
            // When the list only scrolled, place nothing again except the sticky rows.
            let old = stickyFrames(offset: bounds.minY)
            let moved = stickyFrames(offset: newBounds.minY).filter { old[$0.key] != $0.value }
            context.invalidateItems(at: moved.keys.map { IndexPath(item: $0, section: 0) })
        }
        return context
    }

    private func invalidateLayout(ifChanged isChanged: Bool) {
        if isChanged {
            invalidateLayout()
        }
    }

    // MARK: - Sticky rows

    /// The height covered at the top once every sticky row has stopped.
    var stickyHeight: CGFloat {
        let heights = stickyRows.map { rows[$0].minimumHeight }
        return configuration.stickyStyle == .stacked ? heights.reduce(0, +) : heights.max() ?? 0
    }

    /// The places of the sticky rows at this scroll position.
    private func stickyFrames(offset: CGFloat) -> [Int: CGRect] {
        var line = offset + stickyTop
        var frames: [Int: CGRect] = [:]
        for (index, row) in stickyRows.enumerated() {
            guard var frame = rowFrame(at: row) else {
                continue
            }
            let minimumHeight = rows[row].minimumHeight
            let maxY = frame.maxY
            switch configuration.stickyStyle {
            case .stacked:
                frame.origin.y = max(frame.minY, line)
                line += minimumHeight
            case .nearest:
                let next = index + 1 < stickyRows.count ? edges[stickyRows[index + 1]] : .greatestFiniteMagnitude
                frame.origin.y = max(frame.minY, min(line, next - minimumHeight))
            }
            if row == 0, rows[row].isFlexible {
                frame.origin.y = min(frame.minY, offset + stickyTop)
            }
            // The bottom edge moves with the other rows until the row reaches its minimum height.
            frame.size.height = max(minimumHeight, maxY - frame.minY)
            frames[row] = frame
        }
        return frames
    }

    // MARK: - Replacing rows

    /// Takes the new rows, just before the collection view changes.
    /// - Parameters:
    ///   - initialRow: The row to show at the top when the list opens.
    ///   - pendingIDs: Rows further down whose heights are not calculated yet.
    func setRows(
        _ newRows: [Row], initialRow: Int, pendingIDs newPendingIDs: any Sequence<AnyHashable>, animated: Bool
    ) {
        before = animated ? collectionView.map { makeSnapshot(bounds: $0.bounds) } : nil
        self.newRows = (newRows, initialRow)
        pendingIDs = newPendingIDs
    }

    /// Adds rows below the current ones.
    func append(_ addedRows: [Row], pendingIDs newPendingIDs: any Sequence<AnyHashable>) {
        setRows(rows + addedRows, initialRow: initialRow, pendingIDs: newPendingIDs, animated: false)
    }

    private func makeSnapshot(bounds: CGRect) -> Snapshot {
        let sticky = stickyFrames(offset: bounds.minY)
        let frames = rows.indices.compactMap { index in
            (sticky[index] ?? rowFrame(at: index)).map { (rows[index].id, $0) }
        }
        return Snapshot(
            ids: rows.map(\.id),
            frames: Dictionary(uniqueKeysWithValues: frames),
            pendingIDs: Set(pendingIDs),
            bounds: bounds
        )
    }

    override func prepare(forCollectionViewUpdates updateItems: [UICollectionViewUpdateItem]) {
        super.prepare(forCollectionViewUpdates: updateItems)
        if let before {
            let offset = targetContentOffset(forProposedContentOffset: before.bounds.origin)
            after = makeSnapshot(bounds: CGRect(origin: offset, size: before.bounds.size))
        }
    }

    override func finalizeCollectionViewUpdates() {
        super.finalizeCollectionViewUpdates()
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
        return attributes(for: after.ids[indexPath.item], at: indexPath, shownIn: after, hiddenIn: before)
    }

    /// A row that leaves the screen moves to its new place. A removed row fades out where it was.
    override func finalLayoutAttributesForDisappearingItem(
        at indexPath: IndexPath
    ) -> UICollectionViewLayoutAttributes? {
        guard let before, let after else {
            return super.finalLayoutAttributesForDisappearingItem(at: indexPath)
        }
        return attributes(for: before.ids[indexPath.item], at: indexPath, shownIn: before, hiddenIn: after)
    }

    /// Where a row that enters the screen starts, or where a row that leaves the screen goes.
    /// Rows keep their order and start just outside the screen, so that distant rows do not flash past.
    private func attributes(
        for id: AnyHashable, at indexPath: IndexPath, shownIn shown: Snapshot, hiddenIn hidden: Snapshot
    ) -> UICollectionViewLayoutAttributes? {
        guard let frame = shown.frames[id] else {
            return nil
        }
        let attributes = attributes(at: indexPath, frame: frame)
        guard let minY = hidden.minY(of: id) else {
            attributes.alpha = 0
            return attributes
        }
        let highest = hidden.bounds.minY - max(0, shown.bounds.maxY - frame.minY)
        let lowest = hidden.bounds.maxY + max(0, frame.minY - shown.bounds.minY)
        attributes.frame.origin.y = min(max(minY, highest), lowest)
        return attributes
    }

    override func targetContentOffset(forProposedContentOffset proposed: CGPoint) -> CGPoint {
        guard let collectionView else {
            return proposed
        }
        var y = proposed.y
        if let anchor {
            y = rowFrame(at: anchor.row).map { $0.minY - anchor.minY } ?? y
        }
        let insets = collectionView.adjustedContentInset
        let maxY = collectionViewContentSize.height + insets.bottom - collectionView.bounds.height
        return CGPoint(x: proposed.x, y: max(-insets.top, min(y, maxY)))
    }
}

/// The place of a row, and how far it has shrunk or stretched.
final class HitchlessLayoutAttributes: UICollectionViewLayoutAttributes {
    // `isEqual` is declared as callable from any thread, so isolation is turned off. Only the main thread uses this.
    nonisolated(unsafe) var stretch: CGFloat = 0

    override func copy(with zone: NSZone? = nil) -> Any {
        let copy = super.copy(with: zone)
        (copy as? HitchlessLayoutAttributes)?.stretch = stretch
        return copy
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? HitchlessLayoutAttributes, other.stretch == stretch else {
            return false
        }
        return super.isEqual(object)
    }
}
