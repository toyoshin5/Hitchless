import Hitchless
import UIKit

/// The same cell in three arrangements, written with Apple's API only. Estimated heights let Hitchless set the calculated ones.
final class LayoutsViewController: UIViewController {
    private enum Section: CaseIterable {
        case carousel, grid, rows

        @MainActor
        func makeLayout() -> NSCollectionLayoutSection {
            let itemWidth: NSCollectionLayoutDimension = switch self {
            case .carousel: .absolute(260)
            case .grid: .fractionalWidth(1 / 2)
            case .rows: .fractionalWidth(1)
            }
            let item = NSCollectionLayoutItem(layoutSize: .init(widthDimension: itemWidth, heightDimension: .estimated(200)))
            let group = NSCollectionLayoutGroup.horizontal(
                layoutSize: .init(widthDimension: self == .carousel ? itemWidth : .fractionalWidth(1), heightDimension: .estimated(200)),
                repeatingSubitem: item, count: self == .grid ? 2 : 1
            )
            group.interItemSpacing = .fixed(8)
            let section = NSCollectionLayoutSection(group: group)
            section.orthogonalScrollingBehavior = self == .carousel ? .continuous : .none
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
