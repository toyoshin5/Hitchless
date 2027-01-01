import UIKit

/// A cell that only shows finished frames. Subclass it, and place the views in `show(_:frames:)`.
/// Works in every layout that lets cells decide their height, such as `.estimated` heights of `UICollectionViewCompositionalLayout`.
open class HitchlessCell<Item: HitchlessItem>: UICollectionViewCell {
    var item: Item?
    var framesProvider: ((Item, HitchlessEnvironment) -> Item.Frames)?
    private var shown: (environment: HitchlessEnvironment, height: CGFloat)?

    /// Assigns the content and the frames to the views.
    open func show(_ item: Item, frames: Item.Frames) {}

    func update(in environment: HitchlessEnvironment) {
        guard let item, let frames = framesProvider?(item, environment) else {
            return
        }
        shown = (environment, frames.height)
        show(item, frames: frames)
    }

    override open func layoutSubviews() {
        super.layoutSubviews()
        // The width or the text size changed, but the height did not.
        if shown != nil, shown?.environment != HitchlessEnvironment(width: bounds.width, traits: traitCollection) {
            update(in: HitchlessEnvironment(width: bounds.width, traits: traitCollection))
        }
    }

    override public final func preferredLayoutAttributesFitting(
        _ attributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        let environment = HitchlessEnvironment(width: attributes.size.width, traits: traitCollection)
        if shown?.environment != environment {
            update(in: environment)
        }
        return attributes.withFullHeight(shown?.height)
    }
}

extension UICollectionViewLayoutAttributes {
    /// The height a cell needs. A row of `HitchlessListCollectionViewLayout` that shrank or stretched keeps its size.
    func withFullHeight(_ height: CGFloat?) -> UICollectionViewLayoutAttributes {
        let stretch = (self as? HitchlessListLayoutAttributes)?.stretch ?? 0
        if let height, abs(size.height - stretch - height) > 0.1 {
            size.height = height
        }
        return self
    }
}
