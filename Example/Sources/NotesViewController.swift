import Hitchless
import UIKit

final class NotesViewController: UIViewController, UICollectionViewDelegate {
    var onSelect: (Note) -> Void = { _ in }

    private let cell = UICollectionView.CellRegistration<NoteCell, HitchlessPreparedItem<Note>> { cell, _, note in
        cell.show(note)
    }
    private lazy var list = HitchlessCollectionView(in: self)
    private lazy var dataSource = HitchlessDataSource<Note>(collectionView: list) { [cell] list, indexPath, note in
        list.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: note)
    }
    private var notes: [Note] = []
    private var metrics: Note.Metrics?

    override func viewDidLoad() {
        super.viewDidLoad()
        list.frame = view.bounds
        list.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        list.delegate = self
        view.addSubview(list)
    }

    // Called when the width is first known, and when the width or the text size changes
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if metrics != currentMetrics {
            show(notes, animated: false)
        }
    }

    private var currentMetrics: Note.Metrics? {
        guard list.rowWidth > 0 else { return nil }
        return .init(width: list.rowWidth, textSize: traitCollection.preferredContentSizeCategory)
    }

    func show(_ notes: [Note], animated: Bool) {
        self.notes = notes
        metrics = currentMetrics
        dataSource.setRows(
            notes.map { HitchlessRow(content: .item($0)) },
            metrics: metrics,
            animated: animated
        )
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if let note = dataSource.item(at: indexPath)?.item {
            onSelect(note)
        }
    }
}
