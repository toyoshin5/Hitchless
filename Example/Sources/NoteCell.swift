import Hitchless
import UIKit

final class NoteCell: UICollectionViewCell {
    private let label = UILabel()
    private var frames: Note.Frames?

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.numberOfLines = 0
        // Break lines in the same places as the calculation
        label.lineBreakStrategy = []
        contentView.addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ note: HitchlessPreparedItem<Note>) {
        label.text = note.item.text
        label.font = note.frames.font
        frames = note.frames
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = frames?.text ?? .zero
    }
}
