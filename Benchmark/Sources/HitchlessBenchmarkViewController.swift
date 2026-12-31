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
    private let rows: [HitchlessRow<HitchlessPostItem>]
    private let driver: ScrollDriver
    private var currentWidth: CGFloat = 0

    /// One reuse pool for each kind of post
    private let registrations = Post.Kind.allCases.map { _ in
        UICollectionView.CellRegistration<HitchlessPostCell, HitchlessPreparedItem<HitchlessPostItem>> { cell, _, prepared in
            cell.configure(prepared.frames)
        }
    }

    /// Repeated flicks make a list much faster. The default distance is too short for the last flicks, in which the list would
    /// reach the end of the calculated rows
    private lazy var listView = HitchlessCollectionView(in: self, configuration: HitchlessConfiguration(preparationDistance: 20_000))

    private lazy var dataSource = HitchlessDataSource<HitchlessPostItem>(collectionView: listView) { [registrations] list, indexPath, prepared in
        list.dequeueConfiguredReusableCell(using: registrations[prepared.item.post.kind.rawValue], for: indexPath, item: prepared)
    }

    init(posts: [Post], driver: ScrollDriver) {
        rows = posts.map { HitchlessRow(content: .item(HitchlessPostItem(post: $0))) }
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
        listView.frame = view.bounds
        listView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(listView)
        driver.attach(to: listView)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = listView.rowWidth
        if width > 0, width != currentWidth {
            currentWidth = width
            dataSource.setRows(rows, metrics: .init(width: width), animated: false)
        }
    }
}
