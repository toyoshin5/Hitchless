import Hitchless
import UIKit

struct Note: HitchlessItem {
    struct Metrics: Equatable, Sendable {
        let width: CGFloat
        let textSize: UIContentSizeCategory

        var font: UIFont {
            .preferredFont(
                forTextStyle: .body,
                compatibleWith: UITraitCollection(preferredContentSizeCategory: textSize)
            )
        }
    }

    struct Frames: HitchlessItemFrames {
        let font: UIFont
        let text: CGRect
        let rowHeight: CGFloat
    }

    let id: UUID
    let text: String

    func frames(with metrics: Metrics) -> Frames {
        let width = metrics.width - 32
        let height = ceil((text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: .usesLineFragmentOrigin,
            attributes: [.font: metrics.font],
            context: nil
        ).height)
        return Frames(
            font: metrics.font,
            text: CGRect(x: 16, y: 12, width: width, height: height),
            rowHeight: height + 24
        )
    }
}
