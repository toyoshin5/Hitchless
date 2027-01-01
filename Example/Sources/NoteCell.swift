import Hitchless
import UIKit

final class NoteCell: HitchlessCell<Note> {
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.numberOfLines = 0
        // Break lines in the same places as the calculation
        label.lineBreakStrategy = []
        contentView.addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func show(_ note: Note, frames: Note.Frames) {
        label.text = note.text
        label.font = frames.font
        label.frame = frames.text
    }
}
