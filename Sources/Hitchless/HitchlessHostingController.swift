import SwiftUI
import UIKit

/// Hosts the view of a `.swiftUI` row. Keeps state such as text being typed while the row is off screen.
final class HitchlessHostingController: UIHostingController<AnyView> {
    /// The height the content needs at the current row width.
    private(set) var contentHeight: CGFloat = 0

    private weak var list: HitchlessCollectionView?
    /// The cell that shows this row.
    private weak var cell: HitchlessHostingCollectionViewCell?
    private let stretch = HitchlessRowStretch()
    /// Whether the row was removed from the list.
    private var isRemoved = false
    /// The width used for the last measurement, or `nil` before the first one.
    private var measuredWidth: CGFloat?

    init(in list: HitchlessCollectionView) {
        self.list = list
        super.init(rootView: AnyView(EmptyView()))
        safeAreaRegions = []
        view.backgroundColor = .clear
        // If the height changes during layout, the cell's layoutSubviews is not called and the content shifts. Resize with the cell.
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        list.hostingControllers.append(self)
        list.screen?.addChild(self)
        hide()
        didMove(toParent: list.screen)
    }

    @available(*, unavailable)
    dynamic required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// On iOS 18, UIHostingController brings back a sidebar button that the screen removed, so cut the connection.
    override var navigationController: UINavigationController? {
        if #available(iOS 26.0, *) {
            super.navigationController
        } else {
            nil
        }
    }

    /// Measures the height if it was never measured or the row width changed.
    /// - Returns: Whether the height changed.
    @discardableResult
    func measure() -> Bool {
        let width = list?.rowWidth ?? 0
        guard width > 0, measuredWidth != width else {
            return false
        }
        measuredWidth = width
        let oldHeight = contentHeight
        // A height of 0 returns the height the content needs.
        contentHeight = sizeThatFits(in: CGSize(width: width, height: 0)).height
        if view.isHidden {
            view.frame = CGRect(x: 0, y: 0, width: width, height: contentHeight)
        }
        return contentHeight != oldHeight
    }

    /// Replaces the content.
    /// - Parameters:
    ///   - environment: The environment of the SwiftUI screen that contains the list.
    ///   - transaction: Animates the content in the same way if it has an animation.
    func setContent(_ content: AnyView, environment: EnvironmentValues?, transaction: Transaction = .init()) {
        let root = content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { [weak self] height in
                self?.contentHeightChanged(to: height)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .environment(stretch)
        withTransaction(transaction) {
            rootView = environment.map { AnyView(root.environment(\.self, $0)) } ?? AnyView(root)
        }
    }

    /// Cleans up after the row was removed from the list. If it is still on screen, waits until it has disappeared.
    func remove() {
        isRemoved = true
        if view.isHidden {
            hide()
        }
    }

    private func contentHeightChanged(to newHeight: CGFloat) {
        guard view.bounds.width == measuredWidth, abs(newHeight - contentHeight) > 0.1 else {
            return
        }
        contentHeight = newHeight
        list?.onHostingHeightChange()
    }

    // MARK: - Moving in and out of cells

    func attach(to newCell: HitchlessHostingCollectionViewCell) {
        cell = newCell
        newCell.hosting = self
        list?.setNeedsLayout()
    }

    /// Keeps the content in its cell only while the cell is visible. The content keeps its height and follows the row's bottom edge.
    func updatePlacement() {
        guard let cell, cell.hosting === self, !cell.isHidden else {
            if !view.isHidden {
                hide()
            }
            return
        }
        if view.superview !== cell.contentView {
            cell.contentView.addSubview(view)
            view.isHidden = false
        }
        let bounds = cell.bounds
        view.frame = CGRect(x: 0, y: cell.stretch, width: bounds.width, height: bounds.height - cell.stretch)
        if stretch.amount != cell.stretch {
            stretch.amount = cell.stretch
            // Waiting for the next draw would leave the content one frame behind the scroll.
            view.setNeedsLayout()
            view.layoutIfNeeded()
        }
    }

    /// Hides the content in the screen's `view`.
    /// Inside the scroll view, SwiftUI would do work on every scroll even while hidden.
    private func hide() {
        view.isHidden = true
        guard isRemoved else {
            list?.screen?.view.addSubview(view)
            return
        }
        willMove(toParent: nil)
        view.removeFromSuperview()
        removeFromParent()
        list?.hostingControllers.removeAll { $0 === self }
    }
}

/// How far the height of a flexible row differs from its normal height.
/// Read it inside a SwiftUI row with `@Environment(HitchlessRowStretch.self)` to adjust the look.
@Observable
public final class HitchlessRowStretch {
    /// Negative when shrunk, positive when pulled down and stretched.
    public internal(set) var amount: CGFloat = 0
}

/// A cell that shows a SwiftUI row. It borrows the content from `HitchlessHostingController` only while visible.
final class HitchlessHostingCollectionViewCell: UICollectionViewCell {
    /// The current content. Changes when the cell is reused for another row.
    weak var hosting: HitchlessHostingController?
    private(set) var stretch: CGFloat = 0

    override func apply(_ layoutAttributes: UICollectionViewLayoutAttributes) {
        super.apply(layoutAttributes)
        stretch = (layoutAttributes as? HitchlessLayoutAttributes)?.stretch ?? 0
    }
}
