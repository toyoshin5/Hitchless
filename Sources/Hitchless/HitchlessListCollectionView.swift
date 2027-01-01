import UIKit

/// An optional list for one column: rows that stick, headers that shrink, and a scroll position that stays put.
/// Give it rows through `HitchlessDataSource`. For any other arrangement, use an ordinary `UICollectionView`
/// with one of Apple's layouts instead.
public final class HitchlessListCollectionView: UICollectionView {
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

    let listLayout = HitchlessListCollectionViewLayout()
    private var lastOffset = CGPoint.zero

    public init(frame: CGRect = .zero) {
        super.init(frame: frame, collectionViewLayout: listLayout)
        // A list too short to scroll gets no insets for the safe area, and could end up under the top bar.
        alwaysBounceVertical = true
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (list: Self, _) in
            list.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Settings

    /// Decides what each row does at the top of the list. Asked again with every snapshot.
    public var stickyProvider: (AnyHitchlessItem) -> Sticky {
        get { listLayout.stickyProvider }
        set { listLayout.stickyProvider = newValue }
    }

    public var stickyStyle: StickyStyle {
        get { listLayout.stickyStyle }
        set { listLayout.stickyStyle = newValue }
    }

    /// The row to show at the top when the list opens. While visible, it stays in place when rows are added above.
    /// `nil` starts from the first row.
    public var initialItem: AnyHitchlessItem? {
        get { listLayout.initialItem }
        set { listLayout.initialItem = newValue }
    }

    /// The width of every row: the list without side insets and safe areas.
    public var rowWidth: CGFloat {
        listLayout.rowRange.width
    }

    /// The height covered at the top once every sticky row has stopped. Use it to scroll to a row without hiding it.
    public var stickyHeight: CGFloat {
        listLayout.stickyHeight
    }

    /// Keeps a visible row at the same place on screen when the rows change. A sticky row stays where it is stuck.
    /// Ends when the user scrolls or `setContentOffset(_:animated:)` is called, but not when `contentOffset` is set directly.
    /// - Parameter matches: Finds the same row before and after the change.
    public func pinItem(where matches: @escaping (AnyHitchlessItem) -> Bool) {
        listLayout.pinItem(where: matches)
    }

    // MARK: - UICollectionView

    override public func layoutSubviews() {
        updateVisibleArea()
        listLayout.updateRows()
        super.layoutSubviews()
        if contentOffset != lastOffset {
            lastOffset = contentOffset
            if isDragging || isScrollAnimating {
                listLayout.unpinItem()
            }
        }
    }

    override public func setContentOffset(_ contentOffset: CGPoint, animated: Bool) {
        listLayout.unpinItem()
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
