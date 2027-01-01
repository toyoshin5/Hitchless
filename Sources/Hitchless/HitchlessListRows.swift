import UIKit

/// The rows of `HitchlessListCollectionViewLayout` and their places at one moment. Only calculates, and knows no views.
struct HitchlessListRows {
    typealias Sticky = HitchlessListCollectionViewLayout.Sticky
    typealias StickyStyle = HitchlessListCollectionViewLayout.StickyStyle

    struct Row {
        let item: AnyHitchlessItem
        let sticky: Sticky
        var height: CGFloat
        /// Whether `height` is exact. Until then it is an estimate.
        var isMeasured: Bool
        /// Whether the row changed its height by itself. It is measured again without moving its top.
        var isResized = false

        /// The height that is left after the row stops at the top and shrinks.
        var minimumHeight: CGFloat {
            if case .flexible(let minimumHeight?) = sticky { min(minimumHeight, height) } else { height }
        }
    }

    /// The vertical place of a row.
    struct Span: Equatable {
        var minY: CGFloat
        var height: CGFloat
        var maxY: CGFloat { minY + height }
    }

    private(set) var rows: [Row]
    /// The index of the first row of each section.
    private let sectionStarts: [Int]
    private let stickyIndexes: [Int]
    /// The top of each row, followed by the bottom of the last one.
    private(set) var edges: [CGFloat]

    init(sections: [[Row]] = []) {
        rows = sections.flatMap { $0 }
        sectionStarts = sections.reduce(into: [0]) { $0.append($0[$0.count - 1] + $1.count) }.dropLast()
        stickyIndexes = rows.indices.filter { [rows] in rows[$0].sticky != .none }
        edges = rows.reduce(into: [0]) { $0.append($0[$0.count - 1] + $1.height) }
    }

    /// The index of each item.
    var indexes: [AnyHitchlessItem: Int] {
        Dictionary(uniqueKeysWithValues: rows.indices.map { (rows[$0].item, $0) })
    }

    func index(of item: AnyHitchlessItem) -> Int? {
        rows.firstIndex { $0.item == item }
    }

    func index(of indexPath: IndexPath) -> Int? {
        guard sectionStarts.indices.contains(indexPath.section) else {
            return nil
        }
        let index = sectionStarts[indexPath.section] + indexPath.item
        return rows.indices.contains(index) ? index : nil
    }

    func indexPath(of index: Int) -> IndexPath {
        // The last section that starts at or before the row. Empty sections start at the same row as the next one.
        let section = Self.firstIndex(in: sectionStarts.count) { sectionStarts[$0] > index } - 1
        return IndexPath(item: index - sectionStarts[section], section: section)
    }

    // MARK: - Places

    /// The place of a row before it sticks.
    func span(of index: Int) -> Span {
        Span(minY: edges[index], height: rows[index].height)
    }

    /// The rows that are at least partly inside a vertical range, without sticking.
    func indexes(from minY: CGFloat, to maxY: CGFloat) -> Range<Int> {
        let first = Self.firstIndex(in: rows.count) { edges[$0 + 1] > minY }
        let end = Self.firstIndex(in: rows.count) { edges[$0] >= maxY }
        return first..<max(first, end)
    }

    /// The first index that meets a condition that stays true from there on.
    private static func firstIndex(in count: Int, where isMatch: (Int) -> Bool) -> Int {
        var low = 0
        var high = count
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

    mutating func setHeights(_ heights: [Int: CGFloat]) {
        guard let first = heights.keys.min() else {
            return
        }
        for (index, height) in heights {
            rows[index].height = height
            rows[index].isMeasured = true
            rows[index].isResized = false
        }
        for index in first..<rows.count {
            edges[index + 1] = edges[index] + rows[index].height
        }
    }

    mutating func markAsResized(_ index: Int) {
        rows[index].isMeasured = false
        rows[index].isResized = true
    }

    /// The height of the content. Even with few rows, leaves room to bring the initial row to the top,
    /// to shrink flexible rows completely, and to stop every stacked row.
    func contentHeight(visibleHeight: CGFloat, initialIndex: Int?, style: StickyStyle) -> CGFloat {
        var scrollable = stickyIndexes.filter { rows[$0].minimumHeight < rows[$0].height }.map {
            edges[$0 + 1] - rows[$0].minimumHeight
        }
        if let initialIndex {
            scrollable.append(edges[initialIndex])
        }
        if style == .stacked, let last = stickyIndexes.last {
            scrollable.append(edges[last] - stickyIndexes.dropLast().reduce(0) { $0 + rows[$1].minimumHeight })
        }
        return max(edges[rows.count], scrollable.max().map { $0 + visibleHeight } ?? 0)
    }

    // MARK: - Sticky rows

    /// The height covered at the top once every sticky row has stopped.
    func stickyHeight(style: StickyStyle) -> CGFloat {
        let heights = stickyIndexes.map { rows[$0].minimumHeight }
        return style == .stacked ? heights.reduce(0, +) : heights.max() ?? 0
    }

    /// The places of the sticky rows when the top of the visible area is at `top`.
    func stickySpans(top: CGFloat, style: StickyStyle) -> [Int: Span] {
        var line = top
        var spans: [Int: Span] = [:]
        for (order, index) in stickyIndexes.enumerated() {
            let normal = span(of: index)
            let minimumHeight = rows[index].minimumHeight
            var minY: CGFloat
            switch style {
            case .stacked:
                minY = max(normal.minY, line)
                line += minimumHeight
            case .nearest:
                let next = order + 1 < stickyIndexes.count ? edges[stickyIndexes[order + 1]] : .greatestFiniteMagnitude
                minY = max(normal.minY, min(line, next - minimumHeight))
            }
            if index == 0, top < normal.minY, case .flexible = rows[index].sticky {
                minY = top
            }
            // The bottom edge moves with the other rows until the row reaches its minimum height.
            spans[index] = Span(minY: minY, height: max(minimumHeight, normal.maxY - minY))
        }
        return spans
    }
}
