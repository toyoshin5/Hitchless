import Hitchless
import SwiftUI
import UIKit

/// SwiftUI rows above the UIKit cells. The banner shrinks at the top and stretches when pulled down, and the tabs stop below it.
final class StickyViewController: UIViewController {
    private enum Header: Identifiable {
        case banner, tabs

        var id: Self { self }
    }

    private let layout = HitchlessListCollectionViewLayout()
    private lazy var list = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
    private lazy var dataSource = HitchlessDataSource<Int>(collectionView: list)
    private var showsOnlyShortNotes = false

    override func viewDidLoad() {
        super.viewDidLoad()
        list.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        list.alwaysBounceVertical = true
        layout.stickyStyle = .stacked
        layout.stickyProvider = { item in
            switch item.content as? Header {
            case .banner: .flexible(minimumHeight: 60)
            case .tabs: .fixed
            case nil: .none
            }
        }
        view.addSubview(list)
        dataSource.register(NoteCell.self)
        dataSource.register(Header.self, in: self) { [weak self] header in
            switch header {
            case .banner: BannerRow()
            case .tabs: TabsRow { self?.filter(onlyShort: $0) }
            }
        }
        showRows()
    }

    private func filter(onlyShort: Bool) {
        showsOnlyShortNotes = onlyShort
        // Keep the tabs in place while the notes below them are replaced
        layout.pinItem { $0 == AnyHitchlessItem(Header.tabs) }
        showRows()
    }

    private func showRows() {
        var snapshot = HitchlessSnapshot<Int>()
        snapshot.appendSections([0])
        snapshot.appendItems([Header.banner, .tabs])
        snapshot.appendItems(showsOnlyShortNotes ? Note.samples.filter { $0.text.count < 80 } : Note.samples)
        dataSource.apply(snapshot, animatingDifferences: false)
    }
}

private struct BannerRow: View {
    @Environment(HitchlessRowStretch.self) private var stretch

    var body: some View {
        // The content follows the bottom edge of the row
        Text("Notes")
            .font(.title.bold())
            .foregroundStyle(.white)
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 200, alignment: .bottomLeading)
            .background {
                LinearGradient(colors: [.indigo, .teal], startPoint: .top, endPoint: .bottom)
                    .padding(.top, -stretch.amount)
            }
    }
}

private struct TabsRow: View {
    let onChange: (_ onlyShort: Bool) -> Void
    @State private var onlyShort = false

    var body: some View {
        Picker("Notes", selection: $onlyShort) {
            Text("All").tag(false)
            Text("Short").tag(true)
        }
        .pickerStyle(.segmented)
        .padding()
        .background(.background)
        .onChange(of: onlyShort) { onChange(onlyShort) }
    }
}
