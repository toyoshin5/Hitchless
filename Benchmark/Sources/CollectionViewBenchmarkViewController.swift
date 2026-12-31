import SwiftUI
import UIKit

struct CollectionViewBenchmarkContainer: UIViewControllerRepresentable {
    let posts: [Post]
    let usesFlowLayout: Bool
    let driver: ScrollDriver

    func makeUIViewController(context: Context) -> CollectionViewBenchmarkViewController {
        CollectionViewBenchmarkViewController(posts: posts, usesFlowLayout: usesFlowLayout, driver: driver)
    }

    func updateUIViewController(_ uiViewController: CollectionViewBenchmarkViewController, context: Context) {}
}

/// Self-sizing Auto Layout cells in a compositional layout, or the same cells in a flow layout with exact heights
final class CollectionViewBenchmarkViewController: UIViewController {
    private let posts: [Post]
    /// Prepared before the list appears, so that scrolling only has to show it
    private let contents: [PostContent]
    private let usesFlowLayout: Bool
    private let driver: ScrollDriver
    /// The row heights for the flow layout, measured before the list appears
    private var heights: [CGFloat] = []
    private var dataSource: UICollectionViewDiffableDataSource<Int, Int>?

    init(posts: [Post], usesFlowLayout: Bool, driver: ScrollDriver) {
        self.posts = posts
        contents = posts.map(PostContent.init)
        self.usesFlowLayout = usesFlowLayout
        self.driver = driver
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let collectionView = UICollectionView(
            frame: view.bounds, collectionViewLayout: usesFlowLayout ? makeFlowLayout() : makeCompositionalLayout()
        )
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = .systemBackground
        collectionView.delegate = self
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

    private func makeCompositionalLayout() -> UICollectionViewLayout {
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(350))
        let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
        return UICollectionViewCompositionalLayout(section: NSCollectionLayoutSection(group: group))
    }

    /// Every row is measured before the list appears, so that no height has to be calculated while scrolling
    private func makeFlowLayout() -> UICollectionViewLayout {
        let sizingCells = Post.Kind.allCases.map { _ in AutoLayoutPostCell() }
        let fittingSize = CGSize(width: view.bounds.width, height: 0)
        heights = zip(posts, contents).map { post, content in
            let cell = sizingCells[post.kind.rawValue]
            cell.configure(with: content)
            return cell.contentView.systemLayoutSizeFitting(
                fittingSize, withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
            ).height
        }
        let layout = UICollectionViewFlowLayout()
        layout.estimatedItemSize = .zero
        layout.minimumLineSpacing = 0
        return layout
    }
}

extension CollectionViewBenchmarkViewController: UICollectionViewDelegateFlowLayout {
    func collectionView(
        _ collectionView: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        CGSize(width: collectionView.bounds.width, height: heights[indexPath.item])
    }
}
