import UIKit

/// A vertical list. Give it rows through `HitchlessDataSource`. The `delegate` is free for you to use.
public final class HitchlessCollectionView: UICollectionView {
    let configuration: HitchlessConfiguration
    let listLayout: HitchlessCollectionViewLayout
    /// The view controller that hosts the contents of SwiftUI rows.
    private(set) weak var screen: UIViewController?

    var hostingControllers: [HitchlessHostingController] = []
    /// The height of a SwiftUI row changed.
    var onHostingHeightChange: () -> Void = {}
    /// The scroll position changed.
    var onScroll: () -> Void = {}
    /// The user scrolled, or the app moved the list somewhere else.
    var onScrollRequest: () -> Void = {}
    private var lastOffset = CGPoint.zero

    private let hostingCell = CellRegistration<HitchlessHostingCollectionViewCell, HitchlessHostingController> {
        $2.attach(to: $0)
    }

    /// - Parameter screen: The view controller that hosts the contents of SwiftUI rows. Put the list inside its `view`.
    public init(in screen: UIViewController, configuration: HitchlessConfiguration = .init()) {
        self.screen = screen
        self.configuration = configuration
        listLayout = HitchlessCollectionViewLayout(configuration: configuration)
        super.init(frame: .zero, collectionViewLayout: listLayout)
        // A list too short to scroll gets no insets for the safe area, and could end up under the top bar.
        alwaysBounceVertical = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The width of every row: the list without side insets and safe areas.
    public var rowWidth: CGFloat {
        listLayout.rowRange(in: self).width
    }

    /// A cell that shows a SwiftUI row.
    func dequeueHostingCell(
        showing hosting: HitchlessHostingController, for indexPath: IndexPath
    ) -> UICollectionViewCell {
        dequeueConfiguredReusableCell(using: hostingCell, for: indexPath, item: hosting)
    }

    override public func layoutSubviews() {
        updateVisibleArea()
        if hostingControllers.map({ $0.measure() }).contains(true) {
            onHostingHeightChange()
        }
        super.layoutSubviews()
        for hosting in hostingControllers {
            hosting.updatePlacement()
        }
        if contentOffset != lastOffset {
            lastOffset = contentOffset
            if isDragging || isScrollAnimating {
                onScrollRequest()
            }
            onScroll()
        }
    }

    override public func setContentOffset(_ contentOffset: CGPoint, animated: Bool) {
        onScrollRequest()
        super.setContentOffset(contentOffset, animated: animated)
    }

    override public var frame: CGRect {
        get { super.frame }
        set {
            let offset = contentOffset
            let isResized = newValue.size != frame.size
            super.frame = newValue
            if isResized {
                // On rotation and other size changes UIKit keeps the middle row in place. Keep the top row instead.
                contentOffset = offset
            }
        }
    }

    override public var contentInset: UIEdgeInsets {
        willSet {
            // Smaller insets make the content taller. Grow it first, or the scroll position is pushed back up.
            contentSize.height += max(0, contentInset.top + contentInset.bottom - newValue.top - newValue.bottom)
        }
    }

    override public func adjustedContentInsetDidChange() {
        super.adjustedContentInsetDidChange()
        updateVisibleArea()
        contentSize = listLayout.collectionViewContentSize
    }

    private func updateVisibleArea() {
        listLayout.visibleHeight = bounds.height - adjustedContentInset.top - adjustedContentInset.bottom
        listLayout.stickyTop = adjustedContentInset.top
    }
}
