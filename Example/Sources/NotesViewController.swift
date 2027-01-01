import Hitchless
import UIKit

final class NotesViewController: UIViewController, UICollectionViewDelegate {
    var onSelect: (Note) -> Void = { _ in }

    private lazy var list = UICollectionView(
        frame: view.bounds,
        collectionViewLayout: HitchlessListCollectionViewLayout()
    )
    private lazy var dataSource = HitchlessDataSource<Int>(collectionView: list)

    override func viewDidLoad() {
        super.viewDidLoad()
        list.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        list.alwaysBounceVertical = true
        list.delegate = self
        view.addSubview(list)
        dataSource.register(NoteCell.self)
    }

    func show(_ notes: [Note], animated: Bool) {
        loadViewIfNeeded()
        var snapshot = HitchlessSnapshot<Int>()
        snapshot.appendSections([0])
        snapshot.appendItems(notes)
        dataSource.apply(snapshot, animatingDifferences: animated)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if let note = dataSource.itemIdentifier(for: indexPath)?.content as? Note {
            onSelect(note)
        }
    }
}
