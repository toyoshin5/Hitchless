@testable import Hitchless
import SwiftUI
import Testing
import UIKit

/// Tests cells that have nothing but an id and a height.
@MainActor
struct HitchlessTests {
    private struct Item: HitchlessItem {
        struct Frames: HitchlessFrames {
            let height: CGFloat
            /// Different for each calculation.
            let calculation = UUID()
        }

        let id: Int
        var height: CGFloat = 100
        /// Whether the row gets lower when the list gets wider, like text.
        var wraps = false

        func frames(in environment: HitchlessEnvironment) -> Frames {
            wraps ? Frames(height: height * 400 / environment.width) : Frames(height: environment.textSize == .accessibilityLarge ? height * 2 : height)
        }
    }

    private final class ItemCell: HitchlessCell<Item> {
        private(set) var shownHeight: CGFloat = 0

        override func show(_ item: Item, frames: Item.Frames) {
            shownHeight = frames.height
        }
    }

    /// A row shown by SwiftUI.
    private struct Header: Identifiable, Equatable {
        let id = "header"
    }

    /// A row whose cell measures itself with Auto Layout.
    private struct Note: Identifiable, Equatable {
        let id: Int
        var height: CGFloat = 100
    }

    private final class NoteCell: UICollectionViewCell {
        private lazy var height = contentView.heightAnchor.constraint(equalToConstant: 0)

        func show(_ note: Note) {
            height.constant = note.height
            height.priority = .init(999)
            height.isActive = true
        }
    }

    private typealias Sticky = HitchlessListCollectionViewLayout.Sticky
    private typealias Row = (item: AnyHitchlessItem, sticky: Sticky)

    @MainActor
    private final class Screen<Layout: UICollectionViewLayout> {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        let layout: Layout
        let list: UICollectionView
        let dataSource: HitchlessDataSource<Int>
        let controller = UIViewController()
        /// The view of the SwiftUI row.
        var header = AnyView(Color.clear.frame(height: 50))

        /// The hosted views of SwiftUI rows.
        var hostedViews: [UIView] {
            controller.children.compactMap(\.view)
        }

        init(_ layout: Layout, usesConstraints: Bool = false) {
            self.layout = layout
            list = UICollectionView(frame: .zero, collectionViewLayout: layout)
            dataSource = HitchlessDataSource(collectionView: list)
            dataSource.register(ItemCell.self)
            dataSource.register(UICollectionView.CellRegistration<NoteCell, Note> { cell, _, note in cell.show(note) })
            dataSource.register(Header.self, in: controller) { [weak self] _ in self?.header }
            // A list too short to scroll gets no insets for the safe area.
            list.alwaysBounceVertical = true
            list.contentInsetAdjustmentBehavior = .never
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

        func show(_ items: [AnyHitchlessItem]) async {
            var snapshot = HitchlessSnapshot<Int>()
            snapshot.appendSections([0])
            snapshot.appendItems(items)
            await dataSource.apply(snapshot, animatingDifferences: false)
            await finishCalculation()
        }

        func scroll(to offset: CGFloat) async {
            list.contentOffset.y = offset
            list.layoutIfNeeded()
            await finishCalculation()
        }

        func frame(ofRow index: Int) -> CGRect? {
            list.layoutAttributesForItem(at: [0, index])?.frame
        }

        func finishCalculation() async {
            list.layoutIfNeeded()
            while dataSource.cache.isCalculating {
                await Task.yield()
            }
            list.layoutIfNeeded()
        }
    }

    @Observable
    final class HeaderModel {
        var height: CGFloat = 50
    }

    private struct HeaderView: View {
        let model: HeaderModel

        var body: some View {
            Color.clear.frame(height: model.height)
        }
    }

    private func makeListScreen(usesConstraints: Bool = false) -> Screen<HitchlessListCollectionViewLayout> {
        Screen(HitchlessListCollectionViewLayout(), usesConstraints: usesConstraints)
    }

    /// Cells of equal width in one of Apple's layouts, 20 pt apart.
    private func makeGridScreen(columns: Int, usesFlowLayout: Bool = false) -> Screen<UICollectionViewLayout> {
        if usesFlowLayout {
            let layout = UICollectionViewFlowLayout()
            layout.estimatedItemSize = CGSize(width: (400 - 20 * CGFloat(columns - 1)) / CGFloat(columns), height: 200)
            layout.minimumInteritemSpacing = 20
            layout.minimumLineSpacing = 20
            return Screen(layout)
        }
        let item = NSCollectionLayoutItem(layoutSize: .init(
            widthDimension: .fractionalWidth(1 / CGFloat(columns)), heightDimension: .estimated(200)
        ))
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(200)),
            repeatingSubitem: item, count: columns
        )
        group.interItemSpacing = .fixed(20)
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = 20
        return Screen(UICollectionViewCompositionalLayout(section: section))
    }

    /// The places of the visible sticky rows, measured from the top of the screen.
    private func stickyFrames(
        _ rows: [Row], offset: CGFloat, style: HitchlessListCollectionViewLayout.StickyStyle
    ) async -> [CGRect] {
        let screen = makeListScreen()
        screen.layout.stickyStyle = style
        screen.layout.stickyProvider = { item in rows.first { $0.item == item }?.sticky ?? .none }
        await screen.show(rows.map(\.item))
        await screen.scroll(to: offset)
        // UIKit may keep cells that left the screen, so look only at visible rows.
        return screen.list.indexPathsForVisibleItems.sorted().filter { rows[$0.item].sticky != .none }.compactMap { path in
            screen.list.cellForItem(at: path)?.frame.offsetBy(dx: 0, dy: -screen.list.contentOffset.y)
        }
    }

    private func stickyMinYs(offset: CGFloat, style: HitchlessListCollectionViewLayout.StickyStyle) async -> [CGFloat] {
        let rows = (0..<30).map { row($0, sticky: [2, 5].contains($0) ? .fixed : .none) }
        return await stickyFrames(rows, offset: offset, style: style).map(\.minY)
    }

    private func row(_ id: Int, height: CGFloat = 100, sticky: Sticky = .none) -> Row {
        (item(id, height: height), sticky)
    }

    private func item(_ id: Int, height: CGFloat = 100) -> AnyHitchlessItem {
        AnyHitchlessItem(Item(id: id, height: height))
    }

    private let header = AnyHitchlessItem(Header())

    private func items(_ range: Range<Int>) -> [AnyHitchlessItem] {
        range.map { item($0) }
    }

    @Test("The initial row opens at the top and stays there when rows are added above", arguments: [false, true])
    func initialRowIsShownAtTop(usesConstraints: Bool) async {
        let screen = makeListScreen(usesConstraints: usesConstraints)
        screen.layout.initialItem = item(7)
        await screen.show(items(5..<10))
        #expect(screen.list.contentOffset.y == 200)

        await screen.show(items(0..<10))
        #expect(screen.list.contentOffset.y == 700)
    }

    @Test("Only changed rows are calculated again, unless the text size changes")
    func onlyChangedRowsAreRecalculated() async {
        let screen = makeListScreen()
        func calculations(_ items: [AnyHitchlessItem]) -> [UUID?] {
            items.enumerated().map { index, item in
                (item.content as? Item).flatMap { screen.dataSource.frames(of: $0, at: [0, index])?.calculation }
            }
        }
        func shownHeights() -> [CGFloat?] {
            (0..<3).map { (screen.list.cellForItem(at: [0, $0]) as? ItemCell)?.shownHeight }
        }
        await screen.show(items(0..<3))
        let first = calculations(items(0..<3))

        let changed = [item(0), item(1, height: 150), item(2)]
        await screen.show(changed)
        #expect(zip(calculations(changed), first).map { $0 == $1 } == [true, false, true])
        #expect(shownHeights() == [100, 150, 100])

        screen.controller.traitOverrides.preferredContentSizeCategory = .accessibilityLarge
        screen.window.layoutIfNeeded()
        await screen.finishCalculation()
        #expect(shownHeights() == [200, 300, 200])
        #expect((0..<3).map { screen.frame(ofRow: $0)?.height } == [200, 300, 200])
    }

    @Test("The visible row stays in place when rows are added above")
    func visibleRowStaysWhenRowsAreAddedAbove() async {
        let screen = makeListScreen()
        await screen.show(items(5..<25))
        await screen.scroll(to: 330)

        await screen.show(items(0..<25))
        #expect(screen.list.contentOffset.y == 830)

        // The same while the change is animated.
        var snapshot = screen.dataSource.snapshot()
        snapshot.insertItems([item(40), item(41, height: 170), item(42)], beforeItem: item(2))
        await screen.dataSource.apply(snapshot, animatingDifferences: true)
        await screen.finishCalculation()
        #expect(screen.list.cellForItem(at: [0, 11])?.frame.minY == screen.list.contentOffset.y - 30)
    }

    @Test("A pinned sticky row stays stuck when the rows below are replaced, until the app scrolls elsewhere")
    func pinnedStickyRowStaysWhenListIsReplaced() async {
        let screen = makeListScreen()
        screen.layout.stickyProvider = { $0.content is Header ? .fixed : .none }
        let top = items(0..<2) + [header]
        await screen.show(top + items(3..<30))
        await screen.scroll(to: 1000)
        screen.layout.pinItem { $0.content is Header }

        await screen.show(top + items(14..<40))
        #expect(screen.list.contentOffset.y == 200)

        screen.list.setContentOffset(CGPoint(x: 0, y: 1000), animated: false)
        await screen.show(top + items(15..<40))
        #expect(screen.list.contentOffset.y == 900)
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

        // The same with a cell that measures itself.
        let note = AnyHitchlessItem(Note(id: 0, height: 200))
        #expect(await stickyFrames([(note, .flexible(minimumHeight: 80)), row(1)], offset: 50, style: .stacked).map(\.height) == [150])

        // UIKit rounds the height of a cell to whole pixels. The row below stays where it belongs.
        let uneven = [row(0, height: 200.14, sticky: .flexible(minimumHeight: 80)), row(1, sticky: .fixed)]
        #expect(await stickyFrames(uneven, offset: 50, style: .stacked).map(\.minY) == [0, 150.14])

        let screen = makeListScreen()
        let rows = makeRows(minimumHeight: 80)
        screen.layout.stickyProvider = { item in rows.first { $0.item == item }?.sticky ?? .none }
        await screen.show(rows.map(\.item))
        #expect(screen.list.contentSize.height == 720)
    }

    @Test("Sticky rows are decided again with every snapshot")
    func stickyRowsFollowSnapshots() async {
        let screen = makeListScreen()
        var sticky = Sticky.none
        screen.layout.stickyProvider = { [first = item(0)] in $0 == first ? sticky : .none }
        await screen.show(items(0..<30))
        await screen.scroll(to: 50)
        sticky = .fixed
        await screen.show(items(0..<30))
        #expect(screen.list.cellForItem(at: [0, 0])?.frame.minY == 50)
    }

    @Test("The initial row stays in place when the keyboard inset comes and goes, even with few rows")
    func initialRowStaysWhenBottomInsetChanges() async {
        let screen = makeListScreen()
        screen.layout.initialItem = item(2)
        await screen.show(items(0..<4))

        for inset in [300, 0] as [CGFloat] {
            screen.list.contentInset.bottom = inset
            screen.list.layoutIfNeeded()
            #expect(screen.list.contentOffset.y == 200)
        }
        // The same when the keyboard makes the list itself shorter.
        for (height, usesFrame) in [(300, true), (600, true), (300, false), (600, false)] as [(CGFloat, Bool)] {
            if usesFrame {
                screen.list.frame.size.height = height
            } else {
                screen.list.bounds.size.height = height
                screen.list.center.y = height / 2
            }
            screen.list.layoutIfNeeded()
            #expect(screen.list.contentOffset.y == 200)
        }
    }

    @Test("Rotating keeps the initial row in place below the safe area, even with few rows", arguments: [4, 30], [0, 1, 2, 3])
    func initialRowStaysWhenRotated(rows: Int, way: Int) async {
        let screen = makeListScreen()
        screen.list.contentInsetAdjustmentBehavior = .automatic
        screen.layout.initialItem = AnyHitchlessItem(Item(id: 2, wraps: true))
        func resize(_ size: CGSize, _ insets: UIEdgeInsets, _ change: (@escaping () -> Void) -> Void) {
            let steps: [() -> Void] = [
                { screen.controller.additionalSafeAreaInsets = insets },
                {
                    if way.isMultiple(of: 2) {
                        screen.list.frame = CGRect(origin: .zero, size: size)
                    } else {
                        screen.list.bounds.size = size
                        screen.list.center = CGPoint(x: size.width / 2, y: size.height / 2)
                    }
                }
            ]
            change {
                for step in way < 2 ? steps : steps.reversed() {
                    step()
                    if layoutBetween { screen.window.layoutIfNeeded() }
                }
                screen.window.layoutIfNeeded()
            }
        }
        var layoutBetween = false
        resize(CGSize(width: 400, height: 600), UIEdgeInsets(top: 100, left: 0, bottom: 80, right: 0)) { $0() }
        await screen.show((0..<rows).map { AnyHitchlessItem(Item(id: $0, wraps: true)) })
        for animated in [false, true] { for between in [false, true] {
            layoutBetween = between
            for (size, insets) in [
                (CGSize(width: 900, height: 300), UIEdgeInsets(top: 50, left: 50, bottom: 60, right: 50)),
                (CGSize(width: 400, height: 600), UIEdgeInsets(top: 100, left: 0, bottom: 80, right: 0))
            ] {
                resize(size, insets) { work in
                    if animated { UIView.animate(withDuration: 0.1) { work() } } else { work() }
                }
                let top = screen.list.adjustedContentInset.top
                #expect(screen.list.contentOffset.y + top == 200 * 400 / screen.layout.rowWidth)
            }
        } }
        // Scrolling right after the resize still works.
        screen.list.frame.size.height -= 100
        screen.list.contentOffset.y = -100
        screen.window.layoutIfNeeded()
        #expect(screen.list.contentOffset.y == -100)
    }

    @Test("A short list avoids the safe area and never scrolls sideways", arguments: [
        UIScrollView.ContentInsetAdjustmentBehavior.automatic, .always
    ])
    func listFitsHorizontallyForAnyInsetBehavior(_ behavior: UIScrollView.ContentInsetAdjustmentBehavior) async {
        let screen = makeListScreen()
        screen.list.contentInsetAdjustmentBehavior = behavior
        screen.controller.additionalSafeAreaInsets = .init(top: 50, left: 30, bottom: 20, right: 30)
        screen.window.layoutIfNeeded()
        await screen.show(items(0..<2))

        let inset = screen.list.adjustedContentInset
        #expect(inset.top == screen.list.safeAreaInsets.top && inset.top >= 50)
        #expect(screen.list.contentSize.width + inset.left + inset.right == 400)
        #expect(screen.layout.rowWidth == 340)
        // Rows start 30 points from the left edge of the screen.
        #expect(screen.list.cellForItem(at: [0, 0])?.convert(CGPoint.zero, to: screen.controller.view).x == 30)
    }

    @Test("Left and right content insets limit the row width, also after the list or the insets change")
    func sideInsetsLimitRowWidth() async {
        let screen = makeListScreen()
        screen.controller.additionalSafeAreaInsets.right = 40
        await screen.show([header] + items(0..<30))
        await screen.scroll(to: 500)

        for (width, left, right) in [(400, 0, 40), (1000, 80, 120), (1200, 180, 220), (400, 0, 40)] as [(CGFloat, CGFloat, CGFloat)] {
            screen.list.frame.size.width = width
            screen.list.contentInset.left = left
            screen.list.contentInset.right = right
            screen.layout.invalidateLayout()
            screen.list.layoutIfNeeded()
            #expect(screen.layout.rowWidth == width - left - right)
            #expect(screen.list.contentOffset == CGPoint(x: -left, y: 500))
            #expect(screen.list.cellForItem(at: [0, 7])?.frame.minX == 0)
            #expect(screen.list.contentSize.width + left + right == width)
        }
    }

    @Test("A SwiftUI row sizes to its content, and changes while off screen are applied")
    func hostingRowKeepsUpdatingWhileOffScreen() async throws {
        let screen = makeListScreen()
        let model = HeaderModel()
        screen.header = AnyView(HeaderView(model: model))
        await screen.show([header] + items(0..<30))
        let view = try #require(screen.hostedViews.first)
        #expect(screen.frame(ofRow: 0)?.height == 50)
        #expect(view.superview?.superview is UICollectionViewCell)

        await screen.scroll(to: 2000)
        #expect(view.isHidden)
        model.height = 80
        try? await Task.sleep(for: .milliseconds(100))
        #expect(screen.frame(ofRow: 0)?.height == 80)
        #expect(screen.list.contentOffset.y == 2030)

        await screen.scroll(to: 0)
        #expect(view.frame == CGRect(x: 0, y: 0, width: 400, height: 80))
        #expect(!view.isHidden)
    }

    @Test("The top visible row stays in place when it changes its own height")
    func hostingRowKeepsItsTopWhenResized() async {
        let screen = makeListScreen()
        let model = HeaderModel()
        screen.header = AnyView(HeaderView(model: model))
        await screen.show(items(0..<5) + [header] + items(5..<30))
        await screen.scroll(to: 500)
        model.height = 80
        try? await Task.sleep(for: .milliseconds(100))
        #expect(screen.frame(ofRow: 5) == CGRect(x: 0, y: 500, width: 400, height: 80))
        #expect(screen.list.contentOffset.y == 500)
    }

    @Test("A SwiftUI row follows new content and a new list width, and is cleaned up when removed")
    func hostingRowIsUpdatedAndRemoved() async throws {
        let screen = makeListScreen()
        await screen.show([header] + items(0..<30))
        let view = try #require(screen.hostedViews.first)
        screen.header = AnyView(Color.clear.aspectRatio(2, contentMode: .fit))
        screen.dataSource.updateSwiftUIViews()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(screen.frame(ofRow: 0) == CGRect(x: 0, y: 0, width: 400, height: 200))

        screen.list.frame.size.width = 500
        screen.list.layoutIfNeeded()
        #expect(screen.frame(ofRow: 0) == CGRect(x: 0, y: 0, width: 500, height: 250))
        #expect(view.frame.height == 250)
        #expect(screen.hostedViews == [view])

        await screen.show(items(0..<30))
        #expect(screen.hostedViews.isEmpty)
    }

    @Test("Cells that measure themselves can be mixed in, and the visible row stays when they turn out taller")
    func selfSizingCellsWorkInList() async {
        let screen = makeListScreen()
        let notes = (0..<20).map { AnyHitchlessItem(Note(id: $0, height: 300)) }
        await screen.show(notes + items(0..<20))
        #expect(screen.frame(ofRow: 1) == CGRect(x: 0, y: 300, width: 400, height: 300))

        screen.layout.initialItem = item(5)
        await screen.show(items(0..<20))
        await screen.show([])
        await screen.show(notes + items(0..<20))
        #expect(screen.list.cellForItem(at: [0, 25])?.frame.minY == screen.list.contentOffset.y)
    }

    @Test("Cells in Apple's layouts get the calculated height for their own width, and follow changes", arguments: [false, true])
    func cellsInAppleLayoutsUseCalculatedHeights(usesFlowLayout: Bool) async {
        let screen = makeGridScreen(columns: 2, usesFlowLayout: usesFlowLayout)
        await screen.show(items(0..<100))
        #expect(screen.list.cellForItem(at: [0, 3])?.frame == CGRect(x: 210, y: 120, width: 190, height: 100))

        await screen.show([item(0, height: 150), item(1, height: 150)] + items(2..<100))
        #expect(screen.list.cellForItem(at: [0, 0])?.frame.height == 150)
        #expect(screen.list.cellForItem(at: [0, 3])?.frame.minY == 170)
    }

    @Test("A SwiftUI cell in Apple's layouts keeps its view while off screen, and resizes with its content")
    func hostingCellWorksInAppleLayouts() async throws {
        let screen = makeGridScreen(columns: 1)
        let model = HeaderModel()
        screen.header = AnyView(HeaderView(model: model))
        await screen.show([header] + items(0..<100))
        let view = try #require(screen.hostedViews.first)
        #expect(screen.frame(ofRow: 0)?.height == 50)

        model.height = 80
        try? await Task.sleep(for: .milliseconds(100))
        screen.list.layoutIfNeeded()
        #expect(screen.frame(ofRow: 0)?.height == 80)

        // UIKit makes the cell again when it comes back at once, but only shows it again after a short pause.
        for pause in [0, 100] {
            await screen.scroll(to: 2000)
            #expect(view.isHidden)
            try? await Task.sleep(for: .milliseconds(pause))
            await screen.scroll(to: 0)
            #expect(!view.isHidden && view.superview?.superview is UICollectionViewCell)
            #expect(screen.hostedViews == [view])
        }
    }
}
