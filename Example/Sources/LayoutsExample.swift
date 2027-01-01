import Hitchless
import UIKit

/// The same cell in three arrangements. Each section can use everything that `NSCollectionLayoutSection` offers.
final class LayoutsViewController: UIViewController {
    private enum Section: CaseIterable {
        case carousel, grid, rows

        @MainActor
        func makeLayout() -> NSCollectionLayoutSection {
            let section: NSCollectionLayoutSection = switch self {
            case .carousel: .carousel(itemWidth: 260)
            case .grid: .grid(columns: 2, spacing: 8)
            case .rows: .rows()
            }
            section.interGroupSpacing = 8
            section.contentInsets = .init(top: 8, leading: 16, bottom: 8, trailing: 16)
            return section
        }
    }

    private lazy var list = UICollectionView(
        frame: view.bounds,
        collectionViewLayout: UICollectionViewCompositionalLayout { index, _ in
            Section.allCases[index].makeLayout()
        }
    )
    private lazy var dataSource = HitchlessDataSource<Section>(collectionView: list)

    override func viewDidLoad() {
        super.viewDidLoad()
        list.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(list)
        dataSource.register(NoteCell.self) { cell, _, _ in
            cell.backgroundColor = .secondarySystemBackground
            cell.layer.cornerRadius = 12
        }

        var snapshot = HitchlessSnapshot<Section>()
        snapshot.appendSections(Section.allCases)
        snapshot.appendItems(Array(Note.samples[..<20]), toSection: .carousel)
        snapshot.appendItems(Array(Note.samples[20..<60]), toSection: .grid)
        snapshot.appendItems(Array(Note.samples[60...]), toSection: .rows)
        dataSource.apply(snapshot, animatingDifferences: false)
    }
}
