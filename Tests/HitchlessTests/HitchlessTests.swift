@testable import Hitchless
import SwiftUI
import Testing
import UIKit

/// Tests the list with rows that have nothing but an id and a height.
@MainActor
struct HitchlessTests {
    private struct Item: HitchlessItem {
        struct Frames: HitchlessItemFrames {
            let rowHeight: CGFloat
        }

        let id: Int
        var height: CGFloat = 100

        func frames(with scale: CGFloat) -> Frames {
            Frames(rowHeight: height * scale)
        }
    }

    private typealias Row = HitchlessRow<Item>

    @MainActor
    private final class Screen {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        let list: HitchlessCollectionView
        private(set) lazy var dataSource = HitchlessDataSource<Item>(collectionView: list) { view, path, _ in
            view.dequeueReusableCell(withReuseIdentifier: "row", for: path)
        } swiftUIProvider: { [weak self] _ in
            self?.header
        }
        let controller = UIViewController()
        /// The view of the SwiftUI row.
        var header = AnyView(Color.clear.frame(height: 50))

        /// The hosted views of SwiftUI rows.
        var hostedViews: [UIView] {
            controller.children.compactMap(\.view)
        }

        init(configuration: HitchlessConfiguration = .init(), usesConstraints: Bool = false) {
            list = HitchlessCollectionView(in: controller, configuration: configuration)
            list.contentInsetAdjustmentBehavior = .never
            list.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "row")
            window.rootViewController = controller
            controller.view.addSubview(list)
            if usesConstraints {
                list.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    list.topAnchor.constraint(equalTo: controller.view.topAnchor),
                    list.bottomAnchor.constraint(equalTo: controller.view.bottomAnchor),
                    list.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor),
                    list.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor)
                ])
            } else {
                list.frame = window.bounds
            }
            window.isHidden = false
            window.layoutIfNeeded()
        }

        func show(_ rows: [Row], initialID: Row.ID? = nil, scale: CGFloat = 1) async {
            dataSource.setRows(rows, initialID: initialID, metrics: scale, animated: false)
            await finishCalculation()
        }

        func scroll(to offset: CGFloat) async {
            list.contentOffset.y = offset
            list.layoutIfNeeded()
            await finishCalculation()
        }

        private func finishCalculation() async {
            while dataSource.isCalculating {
                await Task.yield()
            }
            list.layoutIfNeeded()
        }
    }

    @Observable
    final class HeaderModel {
        var height: CGFloat = 50
    }

    private struct Header: View {
        let model: HeaderModel

        var body: some View {
            Color.clear.frame(height: model.height)
        }
    }

    /// The places of the visible sticky rows, measured from the top of the screen.
    private func stickyFrames(
        _ rows: [Row], offset: CGFloat, style: HitchlessConfiguration.StickyStyle
    ) async -> [CGRect] {
        let screen = Screen(configuration: .init(stickyStyle: style))
        await screen.show(rows)
        await screen.scroll(to: offset)
        // UIKit may keep cells that left the screen, so look only at visible rows.
        return screen.list.indexPathsForVisibleItems.sorted().filter { rows[$0.item].sticky != .none }.compactMap { path in
            screen.list.cellForItem(at: path)?.frame.offsetBy(dx: 0, dy: -screen.list.contentOffset.y)
        }
    }

    private func stickyMinYs(offset: CGFloat, style: HitchlessConfiguration.StickyStyle) async -> [CGFloat] {
        let rows = (0..<30).map { row($0, sticky: [2, 5].contains($0) ? .fixed : .none) }
        return await stickyFrames(rows, offset: offset, style: style).map(\.minY)
    }

    private func row(_ id: Int, height: CGFloat = 100, sticky: Row.Sticky = .none) -> Row {
        Row(content: .item(Item(id: id, height: height)), sticky: sticky)
    }

    private func header(sticky: Row.Sticky = .none) -> Row {
        Row(content: .swiftUI(id: "header"), sticky: sticky)
    }

    private func rows(_ range: Range<Int>) -> [Row] {
        range.map { row($0) }
    }

    @Test("The initial row opens at the top and stays there when rows are added above", arguments: [false, true])
    func initialRowIsShownAtTop(usesConstraints: Bool) async {
        let screen = Screen(usesConstraints: usesConstraints)
        await screen.show(rows(5..<10), initialID: .item(7))
        #expect(screen.list.contentOffset.y == 200)

        await screen.show(rows(0..<10), initialID: .item(7))
        #expect(screen.list.contentOffset.y == 700)
    }

    @Test("Only changed rows are calculated again, unless the metrics change")
    func onlyChangedRowsAreRecalculated() async {
        let screen = Screen()
        await screen.show(rows(0..<3))
        let first = (0..<3).map { screen.dataSource.item(withID: $0) }

        let changed = [row(0), row(1, height: 150), row(2)]
        await screen.show(changed)
        #expect((0..<3).map { screen.dataSource.item(withID: $0) === first[$0] } == [true, false, true])

        await screen.show(changed, scale: 2)
        #expect((0..<3).map { screen.dataSource.item(withID: $0)?.frames.rowHeight } == [200, 300, 200])
    }

    @Test("The visible row stays in place when rows are added above")
    func visibleRowStaysWhenRowsAreAddedAbove() async {
        let screen = Screen()
        await screen.show(rows(5..<25))
        await screen.scroll(to: 330)

        await screen.show(rows(0..<25))
        #expect(screen.list.contentOffset.y == 830)
    }

    @Test("A pinned sticky row stays stuck when the rows below are replaced, until the app scrolls elsewhere")
    func pinnedStickyRowStaysWhenListIsReplaced() async {
        let screen = Screen(configuration: .init(stickyStyle: .stacked))
        let top = rows(0..<2) + [header(sticky: .fixed)]
        await screen.show(top + rows(3..<30))
        await screen.scroll(to: 1000)
        screen.dataSource.pinRow { $0.id == .swiftUI("header") }

        await screen.show(top + rows(14..<40))
        #expect(screen.list.contentOffset.y == 200)

        screen.list.setContentOffset(CGPoint(x: 0, y: 1000), animated: false)
        await screen.show(top + rows(15..<40))
        #expect(screen.list.contentOffset.y == 900)
    }

    @Test("The next page is prepared when few rows are left, without duplicates")
    func nextPageIsPreparedByConfiguration() async {
        let screen = Screen(configuration: .init(pageSize: 10, preparationDistance: 300))
        await screen.show(rows(0..<100))
        #expect(screen.dataSource.rows.count == 10)

        await screen.scroll(to: 90)
        #expect(screen.dataSource.rows.count == 10)
        await screen.scroll(to: 110)
        #expect(screen.dataSource.rows.count == 20)
        #expect(screen.list.numberOfItems(inSection: 0) == 20)
        #expect(screen.dataSource.frame(ofRow: 19)?.minY == 1900)
    }

    @Test("Stacked sticky rows pile up from the top")
    func stackedRowsPileUp() async {
        #expect(await stickyMinYs(offset: 100, style: .stacked) == [100, 400])
        #expect(await stickyMinYs(offset: 350, style: .stacked) == [0, 150])
        #expect(await stickyMinYs(offset: 1500, style: .stacked) == [0, 100])
    }

    @Test("The nearest sticky row pushes the previous one away")
    func nearestRowPushesPreviousOne() async {
        #expect(await stickyMinYs(offset: 350, style: .nearest) == [0, 150])
        #expect(await stickyMinYs(offset: 440, style: .nearest) == [-40, 60])
        #expect(await stickyMinYs(offset: 1500, style: .nearest) == [0])
    }

    @Test("A flexible row shrinks to its minimum height with its bottom edge, and stretches when pulled down")
    func stickyRowShrinksAndStretches() async {
        // Even with few rows, the list scrolls far enough to shrink the row completely.
        func makeRows(minimumHeight: CGFloat?) -> [Row] {
            [row(0, height: 200, sticky: .flexible(minimumHeight: minimumHeight)), row(1, height: 40, sticky: .fixed), row(2)]
        }
        func ranges(offset: CGFloat, minimumHeight: CGFloat? = 80) async -> [[CGFloat]] {
            await stickyFrames(makeRows(minimumHeight: minimumHeight), offset: offset, style: .stacked).map {
                [$0.minY, $0.maxY]
            }
        }
        #expect(await ranges(offset: -30) == [[0, 230], [230, 270]])
        #expect(await ranges(offset: 50) == [[0, 150], [150, 190]])
        #expect(await ranges(offset: 120) == [[0, 80], [80, 120]])
        // Without a minimum height, the row only stretches.
        #expect(await ranges(offset: -30, minimumHeight: nil) == [[0, 230], [230, 270]])
        #expect(await ranges(offset: 50, minimumHeight: nil) == [[0, 200], [200, 240]])

        let screen = Screen()
        await screen.show(makeRows(minimumHeight: 80))
        #expect(screen.list.contentSize.height == 720)
    }

    @Test("The initial row stays in place when the keyboard inset comes and goes, even with few rows")
    func initialRowStaysWhenBottomInsetChanges() async {
        let screen = Screen()
        await screen.show(rows(0..<4), initialID: .item(2))

        for inset in [300, 0] as [CGFloat] {
            screen.list.contentInset.bottom = inset
            screen.list.layoutIfNeeded()
            #expect(screen.list.contentOffset.y == 200)
        }
    }

    @Test("A short list avoids the safe area and never scrolls sideways", arguments: [
        UIScrollView.ContentInsetAdjustmentBehavior.automatic, .always
    ])
    func listFitsHorizontallyForAnyInsetBehavior(_ behavior: UIScrollView.ContentInsetAdjustmentBehavior) async {
        let screen = Screen()
        screen.list.contentInsetAdjustmentBehavior = behavior
        screen.controller.additionalSafeAreaInsets = .init(top: 50, left: 30, bottom: 20, right: 30)
        screen.window.layoutIfNeeded()
        await screen.show(rows(0..<2))

        let inset = screen.list.adjustedContentInset
        #expect(inset.top == screen.list.safeAreaInsets.top && inset.top >= 50)
        #expect(screen.list.contentSize.width + inset.left + inset.right == 400)
        #expect(screen.list.rowWidth == 340)
        // Rows start 30 points from the left edge of the screen.
        #expect(screen.list.cellForItem(at: [0, 0])?.convert(CGPoint.zero, to: screen.controller.view).x == 30)
    }

    @Test("Left and right content insets limit the row width, also after the list or the insets change")
    func sideInsetsLimitRowWidth() async {
        let screen = Screen()
        screen.controller.additionalSafeAreaInsets.right = 40
        await screen.show([header()] + rows(0..<30))
        await screen.scroll(to: 500)

        for (width, left, right) in [(400, 0, 40), (1000, 80, 120), (1200, 180, 220), (400, 0, 40)] as [(CGFloat, CGFloat, CGFloat)] {
            screen.list.frame.size.width = width
            screen.list.contentInset.left = left
            screen.list.contentInset.right = right
            screen.list.layoutIfNeeded()
            #expect(screen.list.rowWidth == width - left - right)
            #expect(screen.list.contentOffset == CGPoint(x: -left, y: 500))
            #expect(screen.list.cellForItem(at: [0, 7])?.frame.minX == 0)
            #expect(screen.list.contentSize.width + left + right == width)
        }
    }

    @Test("A SwiftUI row sizes to its content, and changes while off screen are applied")
    func hostingRowKeepsUpdatingWhileOffScreen() async throws {
        let screen = Screen()
        let model = HeaderModel()
        screen.header = AnyView(Header(model: model))
        await screen.show([header()] + rows(0..<30))
        let view = try #require(screen.hostedViews.first)
        #expect(screen.dataSource.frame(ofRow: 0)?.height == 50)
        #expect(view.superview?.superview is UICollectionViewCell)

        await screen.scroll(to: 2000)
        #expect(view.isHidden)
        model.height = 80
        try? await Task.sleep(for: .milliseconds(100))
        #expect(screen.dataSource.frame(ofRow: 0)?.height == 80)

        await screen.scroll(to: 0)
        #expect(view.frame == CGRect(x: 0, y: 0, width: 400, height: 80))
        #expect(!view.isHidden)
    }

    @Test("A SwiftUI row follows new content and a new list width, and is cleaned up when removed")
    func hostingRowIsUpdatedAndRemoved() async throws {
        let screen = Screen()
        await screen.show([header()] + rows(0..<30))
        let view = try #require(screen.hostedViews.first)
        screen.header = AnyView(Color.clear.aspectRatio(2, contentMode: .fit))
        screen.dataSource.reconfigureSwiftUIRows()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(screen.dataSource.frame(ofRow: 0) == CGRect(x: 0, y: 0, width: 400, height: 200))

        screen.list.frame.size.width = 500
        screen.list.layoutIfNeeded()
        #expect(screen.dataSource.frame(ofRow: 0) == CGRect(x: 0, y: 0, width: 500, height: 250))
        #expect(view.frame.height == 250)
        #expect(screen.hostedViews == [view])

        await screen.show(rows(0..<30))
        #expect(screen.hostedViews.isEmpty)
    }
}
