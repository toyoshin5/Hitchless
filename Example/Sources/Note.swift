import Hitchless
import UIKit

struct Note: HitchlessItem {
    struct Frames: HitchlessFrames {
        let font: UIFont
        let text: CGRect
        let height: CGFloat
    }

    let id: UUID
    let text: String

    func frames(in environment: HitchlessEnvironment) -> Frames {
        let font = UIFont.preferredFont(
            forTextStyle: .body,
            compatibleWith: UITraitCollection(preferredContentSizeCategory: environment.textSize)
        )
        let width = environment.width - 32
        let height = ceil((text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: .usesLineFragmentOrigin,
            attributes: [.font: font],
            context: nil
        ).height)
        return Frames(
            font: font,
            text: CGRect(x: 16, y: 12, width: width, height: height),
            height: height + 24
        )
    }
}
