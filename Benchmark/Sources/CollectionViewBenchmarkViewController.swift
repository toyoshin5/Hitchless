import SwiftUI
import UIKit

struct CollectionViewBenchmarkContainer: UIViewControllerRepresentable {
    let posts: [Post]
    let driver: ScrollDriver

    func makeUIViewController(context: Context) -> CollectionViewBenchmarkViewController {
        CollectionViewBenchmarkViewController(posts: posts, driver: driver)
    }

    func updateUIViewController(_ uiViewController: CollectionViewBenchmarkViewController, context: Context) {}
}

/// Self-sizing Auto Layout cells in a compositional layout with estimated heights
final class CollectionViewBenchmarkViewController: UIViewController {
    private let posts: [Post]
    /// Prepared before the list appears, so that scrolling only has to show it
    private let contents: [PostContent]
    private let driver: ScrollDriver
    private var dataSource: UICollectionViewDiffableDataSource<Int, Int>?

    init(posts: [Post], driver: ScrollDriver) {
        self.posts = posts
        contents = posts.map(PostContent.init)
        self.driver = driver
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: makeLayout())
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = .systemBackground
        view.addSubview(collectionView)

        // One reuse pool for each kind of post
        let registrations = Post.Kind.allCases.map { _ in
            UICollectionView.CellRegistration<AutoLayoutPostCell, PostContent> { cell, _, content in
                cell.configure(with: content)
            }
        }
        let dataSource = UICollectionViewDiffableDataSource<Int, Int>(collectionView: collectionView) { [posts, contents] list, indexPath, id in
            list.dequeueConfiguredReusableCell(using: registrations[posts[id].kind.rawValue], for: indexPath, item: contents[id])
        }
        var snapshot = NSDiffableDataSourceSnapshot<Int, Int>()
        snapshot.appendSections([0])
        snapshot.appendItems(posts.map(\.id))
        dataSource.apply(snapshot, animatingDifferences: false)
        self.dataSource = dataSource

        driver.attach(to: collectionView)
    }

    private func makeLayout() -> UICollectionViewLayout {
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(350))
        let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
        return UICollectionViewCompositionalLayout(section: NSCollectionLayoutSection(group: group))
    }
}
