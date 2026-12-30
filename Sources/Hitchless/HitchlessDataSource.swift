import SwiftUI
import UIKit

/// Gives rows to the list. Layout is calculated in the background a page at a time, so that scrolling only has to place rows.
@MainActor
public final class HitchlessDataSource<Item: HitchlessItem> {
    public typealias Row = HitchlessRow<Item>
    public typealias PreparedItem = HitchlessPreparedItem<Item>
    /// Makes the cell for an `.item` row. The library makes the cells for `.swiftUI` rows.
    public typealias CellProvider = (HitchlessCollectionView, IndexPath, PreparedItem) -> UICollectionViewCell

    /// A row in the list, and its height.
    private struct ShownRow {
        let row: Row
        let height: CGFloat
        /// `nil` for a `.swiftUI` row.
        var item: PreparedItem?

        func isSame(as other: ShownRow) -> Bool {
            item === other.item && height == other.height && row.sticky == other.row.sticky
        }
    }

    private let collectionView: HitchlessCollectionView
    private let configuration: HitchlessConfiguration
    /// Up to this many rows are calculated right away instead of in the background.
    private let immediateCalculationLimit = 5
    private var diffableDataSource: UICollectionViewDiffableDataSource<Int, Row.ID>?
    /// All rows given to `setRows`.
    private var allRows: [Row] = []
    /// The ids of the SwiftUI rows in `allRows`.
    private var swiftUIRowIDs: [String] = []
    private var shownRows: [ShownRow] = []
    private var rowIndexes: [Row.ID: Int] = [:]
    private var initialID: Row.ID?
    private var metrics: Item.Metrics?
    /// Goes up each time the metrics change. Rows with an older number are calculated again.
    private var generation = 0
    private var cache: [Item.ID: PreparedItem] = [:]
    /// The contents of `.swiftUI` rows.
    private var hostings: [String: HitchlessHostingController] = [:]
    private let swiftUIProvider: (String) -> AnyView
    private var rowLimit = 0
    private var calculationTask: Task<Void, Never>?
    /// Whether to animate the rows that are being calculated, once they are ready.
    private var animatesPendingRows = false
    /// The row to keep at the same height on screen.
    private var pinnedRow: (matches: (Row) -> Bool, minY: CGFloat)?

    /// The environment for `.swiftUI` rows. When the list is part of a SwiftUI screen, set it before `setRows`.
    public var environment: EnvironmentValues?

    /// - Parameters:
    ///   - cellProvider: Returns the cell for an `.item` row.
    ///   - swiftUIProvider: Returns the view for a `.swiftUI` row from its `id`.
    public init(
        collectionView: HitchlessCollectionView,
        cellProvider: @escaping CellProvider,
        @ViewBuilder swiftUIProvider: @escaping (_ id: String) -> some View = { _ in EmptyView() }
    ) {
        self.collectionView = collectionView
        self.swiftUIProvider = { AnyView(swiftUIProvider($0)) }
        configuration = collectionView.configuration
        diffableDataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { [weak self] _, path, id in
            guard let self else {
                return nil
            }
            switch id {
            case .item(let id):
                return item(withID: id).map { cellProvider(self.collectionView, path, $0) }
            case .swiftUI(let id):
                return hostings[id].map { self.collectionView.dequeueHostingCell(showing: $0, for: path) }
            }
        }
        collectionView.onHostingHeightChange = { [weak self] in
            self?.refresh(animated: false)
        }
        collectionView.onScroll = { [weak self] in
            self?.loadMoreIfNeeded()
        }
        collectionView.onScrollRequest = { [weak self] in
            self?.pinnedRow = nil
        }
    }

    deinit {
        calculationTask?.cancel()
    }

    // MARK: - Preparing rows

    /// Whether rows are being calculated in the background and are not in the list yet.
    public var isCalculating: Bool {
        calculationTask != nil
    }

    /// Replaces the rows. When there is a lot to calculate, it happens in the background before the rows appear.
    /// - Parameters:
    ///   - initialID: The row to show at the top when the list opens. While visible, it stays in place when rows are added above.
    ///     `nil` starts from the first row.
    ///   - newMetrics: What the layout depends on. When it changes, visible rows are calculated first and the rest in the background.
    ///     Pass `nil` while it is unknown, for example before the list has a width. No rows appear until then.
    ///   - animated: Whether to animate added, removed and moved rows.
    ///   - transaction: How to animate changes inside SwiftUI rows.
    public func setRows(
        _ newRows: [Row], initialID: Row.ID? = nil, metrics newMetrics: Item.Metrics?,
        animated: Bool, transaction: Transaction = .init()
    ) {
        allRows = newRows
        self.initialID = initialID
        swiftUIRowIDs = newRows.compactMap(\.swiftUIID)
        for id in swiftUIRowIDs where hostings[id] == nil {
            hostings[id] = HitchlessHostingController(in: collectionView)
        }
        reconfigureSwiftUIRows(transaction: transaction)
        // If nothing below the unchanged top rows was there before, this is a different list. Do not prepare as far as before.
        let unchanged = zip(shownRows, newRows).prefix { $0.row.id == $1.id }.count
        if unchanged < shownRows.count, !newRows.dropFirst(unchanged).contains(where: { rowIndexes[$0.id] != nil }) {
            rowLimit = unchanged
        }
        let isMetricsChanged = metrics != newMetrics
        metrics = newMetrics
        generation += isMetricsChanged ? 1 : 0
        guard isMetricsChanged, !shownRows.isEmpty else {
            refresh(animated: animated)
            return
        }
        let shown = collectionView.listLayout.layoutAttributesForElements(in: collectionView.bounds) ?? []
        let visibleIDs = Set(shown.compactMap { item(at: $0.indexPath)?.item.id })
        calculate(allRows.prefix(rowLimit).compactMap(\.item).filter { visibleIDs.contains($0.id) })
        showRows()
        refresh(animated: false)
    }

    /// Asks `swiftUIProvider` for the views again. When rows change too, `setRows` alone is enough.
    public func reconfigureSwiftUIRows(transaction: Transaction = .init()) {
        for id in swiftUIRowIDs {
            hostings[id]?.setContent(swiftUIProvider(id), environment: environment, transaction: transaction)
        }
    }

    /// The number of rows to prepare at first. Includes every row above the initial one.
    private var minimumRowLimit: Int {
        (allRows.firstIndex { $0.id == initialID } ?? 0) + configuration.pageSize
    }

    private func refresh(animated: Bool) {
        guard let metrics else {
            return
        }
        animatesPendingRows = animated || (calculationTask != nil && animatesPendingRows)
        calculationTask?.cancel()
        calculationTask = nil
        rowLimit = max(rowLimit, minimumRowLimit)
        let missing = allRows.prefix(rowLimit).compactMap(\.item).filter { item in
            cache[item.id].map { $0.generation != generation || $0.item != item } ?? true
        }
        let others = missing.filter { !$0.showsImmediately }
        calculate(missing.filter(\.showsImmediately))
        if others.count <= immediateCalculationLimit {
            calculate(others)
            showRows()
            loadMoreIfNeeded()
            return
        }
        if shownRows.isEmpty {
            apply(preparedRows(), animated: false)
        } else {
            // Update only rows whose heights are known. The others stay as they are until their calculation is done.
            let immediate = allRows.prefix(rowLimit).filter { $0.item?.showsImmediately ?? true }
            let newRows = Dictionary(immediate.map { ($0.id, $0) }) { first, _ in first }
            apply(shownRows.map { newRows[$0.row.id].flatMap(makeShownRow) ?? $0 }, animated: false)
        }
        calculationTask = Task { [weak self, generation] in
            let newItems = await Self.prepare(others, metrics: metrics, generation: generation)
            guard let self, !Task.isCancelled else {
                return
            }
            calculationTask = nil
            store(newItems)
            showRows()
            loadMoreIfNeeded()
        }
    }

    /// Calculates rows on a background thread, and stops when the caller is canceled.
    @concurrent
    private nonisolated static func prepare(
        _ items: [Item], metrics: Item.Metrics, generation: Int
    ) async -> [PreparedItem] {
        var preparedItems: [PreparedItem] = []
        for item in items where !Task.isCancelled {
            preparedItems.append(PreparedItem(item: item, metrics: metrics, generation: generation))
        }
        return preparedItems
    }

    private func calculate(_ items: [Item]) {
        if let metrics {
            store(items.map { PreparedItem(item: $0, metrics: metrics, generation: generation) })
        }
    }

    private func store(_ newItems: [PreparedItem]) {
        for item in newItems {
            cache[item.item.id] = item
        }
    }

    /// Prepares the next rows in the background when few are left below.
    private func loadMoreIfNeeded() {
        guard let metrics, calculationTask == nil, rowLimit < allRows.count,
              collectionView.contentSize.height - collectionView.bounds.maxY < configuration.preparationDistance
        else {
            return
        }
        let page = allRows[rowLimit...].prefix(configuration.pageSize)
        rowLimit += page.count
        calculationTask = Task { [weak self, generation] in
            let newItems = await Self.prepare(page.compactMap(\.item), metrics: metrics, generation: generation)
            guard let self, !Task.isCancelled else {
                return
            }
            calculationTask = nil
            store(newItems)
            append(page)
            loadMoreIfNeeded()
        }
    }

    /// Adds the next rows at the bottom. The existing rows are not checked again, so this stays fast in long lists.
    private func append(_ page: ArraySlice<Row>) {
        collectionView.layoutIfNeeded()
        let oldCount = shownRows.count
        for row in page where rowIndexes[row.id] == nil {
            if let shownRow = makeShownRow(row) {
                rowIndexes[row.id] = shownRows.count
                shownRows.append(shownRow)
            }
        }
        let newRows = shownRows[oldCount...]
        collectionView.listLayout.append(newRows.map { .init($0.row, height: $0.height) }, pendingIDs: pendingIDs)
        if var snapshot = diffableDataSource?.snapshot() {
            snapshot.appendItems(newRows.map(\.row.id))
            diffableDataSource?.apply(snapshot, animatingDifferences: false)
        }
        collectionView.layoutIfNeeded()
    }

    /// The ids of rows further down whose heights are not calculated yet.
    private var pendingIDs: any Sequence<AnyHashable> {
        allRows.dropFirst(rowLimit).lazy.map { AnyHashable($0.id) }
    }

    /// Shows the rows that are ready.
    private func showRows() {
        let animated = animatesPendingRows && collectionView.window != nil
        animatesPendingRows = false
        rowLimit = max(minimumRowLimit, min(rowLimit, allRows.count))
        let newRows = preparedRows()
        cache = Dictionary(uniqueKeysWithValues: newRows.compactMap(\.item).map { ($0.item.id, $0) })
        apply(newRows, animated: animated)
        for (id, hosting) in hostings where !swiftUIRowIDs.contains(id) {
            hostings[id] = nil
            hosting.remove()
        }
    }

    /// The rows in the prepared range that are already calculated.
    private func preparedRows() -> [ShownRow] {
        // The collection view crashes on duplicate ids, so drop the later ones just in case.
        var ids: Set<Row.ID> = []
        return allRows.prefix(rowLimit).compactMap { row in
            makeShownRow(row).flatMap { ids.insert(row.id).inserted ? $0 : nil }
        }
    }

    /// A row with its height, or `nil` if it is not calculated yet.
    private func makeShownRow(_ row: Row) -> ShownRow? {
        switch row.content {
        case .item(let item):
            return cache[item.id].map { ShownRow(row: row, height: $0.frames.rowHeight, item: $0) }
        case .swiftUI(let id):
            return hostings[id].map { hosting in
                hosting.measure()
                return ShownRow(row: row, height: hosting.contentHeight)
            }
        }
    }

    private func apply(_ newRows: [ShownRow], animated: Bool) {
        let changedIDs = newRows.filter { row in
            rowIndexes[row.row.id].map { !shownRows[$0].isSame(as: row) } ?? false
        }.map(\.row.id)
        let isReordered = !shownRows.elementsEqual(newRows) { $0.row.id == $1.row.id }
        guard isReordered || !changedIDs.isEmpty else {
            return
        }
        let layout = collectionView.listLayout
        collectionView.layoutIfNeeded()
        let newIndexes = Dictionary(uniqueKeysWithValues: newRows.enumerated().map { ($1.row.id, $0) })
        let anchor = makeAnchor(for: newRows, indexes: newIndexes)
        shownRows = newRows
        rowIndexes = newIndexes
        layout.setRows(
            newRows.map { .init($0.row, height: $0.height) },
            initialRow: initialID.flatMap { newIndexes[$0] } ?? 0,
            pendingIDs: pendingIDs,
            animated: animated && isReordered
        )
        layout.anchor = anchor

        var snapshot = NSDiffableDataSourceSnapshot<Int, Row.ID>()
        snapshot.appendSections([0])
        snapshot.appendItems(newRows.map(\.row.id))
        snapshot.reconfigureItems(changedIDs)
        diffableDataSource?.apply(snapshot, animatingDifferences: animated)
        if !isReordered {
            layout.invalidateLayout()
        }
        if !animated {
            collectionView.layoutIfNeeded()
            restoreAnchorPosition()
        }
        layout.anchor = nil
    }

    // MARK: - Keeping the scroll position

    /// The row that keeps its place on screen: the pinned row, the initial row, or else the top visible row.
    private func makeAnchor(for newRows: [ShownRow], indexes: [Row.ID: Int]) -> (row: Int, minY: CGFloat)? {
        if let pinnedRow, let index = newRows.firstIndex(where: { pinnedRow.matches($0.row) }) {
            return (index, pinnedRow.minY)
        }
        let offset = collectionView.contentOffset.y
        let top = collectionView.adjustedContentInset.top
        let visible = collectionView.listLayout.rows(from: offset + top, to: collectionView.bounds.maxY)
        if let initialID, let newIndex = indexes[initialID] {
            if shownRows.isEmpty {
                return (newIndex, top)
            }
            if let index = rowIndexes[initialID], visible.contains(index), let frame = frame(ofRow: index) {
                return (newIndex, frame.minY - offset)
            }
        }
        // At the top of the list, stay there so that new rows are visible.
        guard offset + top > 0 else {
            return nil
        }
        for index in visible {
            if let newIndex = indexes[shownRows[index].row.id], let frame = frame(ofRow: index) {
                return (newIndex, frame.minY - offset)
            }
        }
        return nil
    }

    private func restoreAnchorPosition() {
        let target = collectionView.listLayout.targetContentOffset(forProposedContentOffset: collectionView.contentOffset)
        if collectionView.listLayout.anchor != nil, abs(target.y - collectionView.contentOffset.y) > 0.5 {
            collectionView.contentOffset = target
        }
    }

    /// Keeps a visible row at the same place on screen when the rows change. A sticky row stays where it is stuck.
    /// Ends when the user scrolls or `setContentOffset(_:animated:)` is called, but not when `contentOffset` is set directly.
    /// - Parameter matches: Finds the same row before and after the change.
    public func pinRow(where matches: @escaping (Row) -> Bool) {
        let shown = collectionView.listLayout.layoutAttributesForElements(in: collectionView.bounds) ?? []
        pinnedRow = shown.first {
            shownRows.indices.contains($0.indexPath.item) && matches(shownRows[$0.indexPath.item].row)
        }.map {
            (matches, $0.frame.minY - collectionView.contentOffset.y)
        }
    }

    // MARK: - Queries

    /// The rows in the list: those given to `setRows` whose heights are known so far.
    public var rows: [Row] {
        shownRows.map(\.row)
    }

    /// The content and frames of an `.item` row in the list. `nil` for a `.swiftUI` row.
    public func item(at indexPath: IndexPath) -> PreparedItem? {
        shownRows.indices.contains(indexPath.item) ? shownRows[indexPath.item].item : nil
    }

    public func item(withID id: Item.ID) -> PreparedItem? {
        rowIndexes[.item(id)].flatMap { shownRows[$0].item }
    }

    /// The rows that are at least partly on screen. Rows that are only stuck there are not included.
    public var visibleRows: Range<Int> {
        let bounds = collectionView.bounds
        return collectionView.listLayout.rows(from: bounds.minY, to: bounds.maxY).clamped(to: 0..<shownRows.count)
    }

    /// The place of a row in the list. For a sticky row, the place before it sticks.
    public func frame(ofRow index: Int) -> CGRect? {
        collectionView.listLayout.rowFrame(at: index)
    }

    /// The height covered at the top once every sticky row has stopped. Use it to scroll to a row without hiding it.
    public var stickyHeight: CGFloat {
        collectionView.listLayout.stickyHeight
    }
}

private extension HitchlessCollectionViewLayout.Row {
    init(_ row: HitchlessRow<some HitchlessItem>, height: CGFloat) {
        id = row.id
        self.height = height
        isSticky = row.sticky != .none
        if case .flexible(let minimumHeight) = row.sticky {
            isFlexible = true
            self.minimumHeight = min(minimumHeight ?? height, height)
        } else {
            isFlexible = false
            minimumHeight = height
        }
    }
}

private extension HitchlessRow {
    var item: Item? {
        if case .item(let item) = content { item } else { nil }
    }

    var swiftUIID: String? {
        if case .swiftUI(let id) = content { id } else { nil }
    }
}
