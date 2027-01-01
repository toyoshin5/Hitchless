import Hitchless
import SwiftUI
import UIKit

struct HitchlessBenchmarkContainer: UIViewControllerRepresentable {
    let posts: [Post]
    let driver: ScrollDriver

    func makeUIViewController(context: Context) -> HitchlessBenchmarkViewController {
        HitchlessBenchmarkViewController(posts: posts, driver: driver)
    }

    func updateUIViewController(_ uiViewController: HitchlessBenchmarkViewController, context: Context) {}
}

final class HitchlessBenchmarkViewController: UIViewController {
    private let posts: [Post]
    private let driver: ScrollDriver

    private lazy var listView = UICollectionView(frame: view.bounds, collectionViewLayout: HitchlessListCollectionViewLayout())
    private lazy var dataSource = HitchlessDataSource<Int>(collectionView: listView)

    init(posts: [Post], driver: ScrollDriver) {
        self.posts = posts
        self.driver = driver
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        listView.backgroundColor = .systemBackground
        listView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        listView.alwaysBounceVertical = true
        view.addSubview(listView)
        dataSource.register(HitchlessPostCell.self)

        var snapshot = HitchlessSnapshot<Int>()
        snapshot.appendSections([0])
        snapshot.appendItems(posts.map(HitchlessPostItem.init))
        dataSource.apply(snapshot, animatingDifferences: false)
        driver.attach(to: listView)
    }
}
