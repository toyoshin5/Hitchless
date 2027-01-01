import SwiftUI
import UIKit

/// The SwiftUI views of a data source, one for each item. They live longer than the cells that show them.
@MainActor
final class HostingCells {
    private struct Provider {
        weak var parent: UIViewController?
        let content: (AnyHitchlessItem) -> AnyView
    }

    /// The height of a view changed by itself.
    var onHeightChange: (AnyHitchlessItem) -> Void = { _ in }
    private var providers: [ObjectIdentifier: Provider] = [:]
    private var controllers: [AnyHitchlessItem: HitchlessHostingController] = [:]
    /// Views whose items were removed, but that may still be fading out.
    private var removed: [HitchlessHostingController] = []
    private var environment: EnvironmentValues?

    func register(_ type: Any.Type, in parent: UIViewController, content: @escaping (AnyHitchlessItem) -> AnyView) {
        providers[ObjectIdentifier(type)] = Provider(parent: parent, content: content)
    }

    /// `nil` if the item is not shown by SwiftUI.
    func controller(for item: AnyHitchlessItem) -> HitchlessHostingController? {
        guard let provider = providers[item.type], let parent = provider.parent else {
            return nil
        }
        if let controller = controllers[item] {
            return controller
        }
        let controller = HitchlessHostingController(item: item, in: parent)
        controller.onHeightChange = { [weak self] in self?.onHeightChange(item) }
        controller.setContent(provider.content(item), environment: environment)
        controllers[item] = controller
        return controller
    }

    /// Updates the views whose items changed, also while they are off screen.
    func update(with items: Set<AnyHitchlessItem>) {
        for (oldItem, controller) in controllers {
            if let index = items.firstIndex(of: oldItem) {
                let item = items[index]
                if !item.hasSameContent(as: controller.item), let provider = providers[item.type] {
                    controller.item = item
                    controller.setContent(provider.content(item), environment: environment)
                }
            } else {
                controllers[oldItem] = nil
                removed.append(controller)
            }
        }
    }

    func updateAll(environment newEnvironment: EnvironmentValues?, transaction: Transaction) {
        environment = newEnvironment ?? environment
        for controller in controllers.values {
            if let provider = providers[controller.item.type] {
                controller.setContent(provider.content(controller.item), environment: environment, transaction: transaction)
            }
        }
    }

    /// Cleans up the views of removed items once their cells disappeared.
    func cleanUpRemoved() {
        removed.removeAll { controller in
            controller.updatePlacement()
            guard controller.view.isHidden else {
                return false
            }
            controller.willMove(toParent: nil)
            controller.view.removeFromSuperview()
            controller.removeFromParent()
            return true
        }
    }
}

/// Hosts the SwiftUI view of one item. Keeps state such as text being typed while the cell is off screen.
final class HitchlessHostingController: UIHostingController<AnyView> {
    var item: AnyHitchlessItem
    var onHeightChange: () -> Void = {}
    /// The height the content needs at `measuredWidth`.
    private var contentHeight: CGFloat = 0
    /// The width used for the last measurement, or `nil` before the first one.
    private var measuredWidth: CGFloat?
    /// The cell that shows this view.
    private weak var cell: HitchlessHostingCollectionViewCell?
    private let stretch = HitchlessRowStretch()

    init(item: AnyHitchlessItem, in parent: UIViewController) {
        self.item = item
        super.init(rootView: AnyView(EmptyView()))
        safeAreaRegions = []
        view.backgroundColor = .clear
        // If the height changes during layout, the cell's layoutSubviews is not called and the content shifts. Resize with the cell.
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        parent.addChild(self)
        hide()
        didMove(toParent: parent)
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

    // MARK: - Height

    func height(for width: CGFloat) -> CGFloat {
        if width > 0, measuredWidth != width {
            measuredWidth = width
            // A height of 0 returns the height the content needs.
            contentHeight = sizeThatFits(in: CGSize(width: width, height: 0)).height
            if view.isHidden {
                view.frame = CGRect(x: 0, y: 0, width: width, height: contentHeight)
            }
        }
        return contentHeight
    }

    private func contentHeightChanged(to newHeight: CGFloat) {
        guard view.bounds.width == measuredWidth, abs(newHeight - contentHeight) > 0.1 else {
            return
        }
        contentHeight = newHeight
        onHeightChange()
        UIView.performWithoutAnimation {
            cell?.invalidateIntrinsicContentSize()
        }
    }

    // MARK: - Moving in and out of cells

    func attach(to newCell: HitchlessHostingCollectionViewCell) {
        let previous = newCell.hosting
        cell = newCell
        newCell.hosting = self
        if previous !== self {
            previous?.updatePlacement()
        }
        updatePlacement()
    }

    /// Keeps the content in its cell only while the cell is visible. The content keeps its height and follows the cell's bottom edge.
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

    /// Hides the content in the parent's `view`.
    /// Inside the scroll view, SwiftUI would do work on every scroll even while hidden.
    private func hide() {
        view.isHidden = true
        parent?.view.addSubview(view)
    }
}

/// How far the height of a flexible row in `HitchlessListCollectionViewLayout` differs from its normal height.
/// Read it inside a SwiftUI row with `@Environment(HitchlessRowStretch.self)` to adjust the look.
@Observable
public final class HitchlessRowStretch {
    /// Negative when shrunk, positive when pulled down and stretched.
    public internal(set) var amount: CGFloat = 0
}

/// A cell that shows a SwiftUI view. It borrows the view from `HitchlessHostingController` only while visible.
final class HitchlessHostingCollectionViewCell: UICollectionViewCell {
    /// The current content. Changes when the cell is reused for another item.
    weak var hosting: HitchlessHostingController?
    private(set) var stretch: CGFloat = 0
    private var visibility: NSKeyValueObservation?

    override init(frame: CGRect) {
        super.init(frame: frame)
        // A cell that comes back soon after it left the screen is only shown again. UIKit calls none of its methods.
        visibility = layer.observe(\.isHidden) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.hosting?.updatePlacement()
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func apply(_ layoutAttributes: UICollectionViewLayoutAttributes) {
        super.apply(layoutAttributes)
        stretch = (layoutAttributes as? HitchlessListLayoutAttributes)?.stretch ?? 0
        hosting?.updatePlacement()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        hosting?.updatePlacement()
    }

    override func preferredLayoutAttributesFitting(
        _ attributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        attributes.withFullHeight(hosting?.height(for: attributes.size.width))
    }
}
