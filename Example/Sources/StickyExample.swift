import Hitchless
import SwiftUI
import UIKit

/// SwiftUI rows above the UIKit cells. The banner shrinks at the top and stretches when pulled down, and the tabs stop below it.
final class StickyViewController: UIViewController {
    private let cell = UICollectionView.CellRegistration<NoteCell, HitchlessPreparedItem<Note>> { cell, _, note in
        cell.show(note)
    }
    private lazy var list = HitchlessCollectionView(in: self, configuration: .init(stickyStyle: .stacked))
    private lazy var dataSource = HitchlessDataSource<Note>(collectionView: list) { [cell] list, indexPath, note in
        list.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: note)
    } swiftUIProvider: { [weak self] id in
        switch id {
        case "banner": BannerRow()
        case "tabs": TabsRow { self?.filter(onlyShort: $0) }
        default: EmptyView()
        }
    }
    private var showsOnlyShortNotes = false
    private var metrics: Note.Metrics?

    override func viewDidLoad() {
        super.viewDidLoad()
        list.frame = view.bounds
        list.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(list)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if metrics != currentMetrics {
            showRows()
        }
    }

    private var currentMetrics: Note.Metrics? {
        guard list.rowWidth > 0 else { return nil }
        return .init(width: list.rowWidth, textSize: traitCollection.preferredContentSizeCategory)
    }

    private func filter(onlyShort: Bool) {
        showsOnlyShortNotes = onlyShort
        // Keep the tabs in place while the notes below them are replaced
        dataSource.pinRow { $0.id == .swiftUI("tabs") }
        showRows()
    }

    private func showRows() {
        metrics = currentMetrics
        let notes = showsOnlyShortNotes ? Note.samples.filter { $0.text.count < 80 } : Note.samples
        dataSource.setRows(
            [
                HitchlessRow(content: .swiftUI(id: "banner"), sticky: .flexible(minimumHeight: 60)),
                HitchlessRow(content: .swiftUI(id: "tabs"), sticky: .fixed)
            ] + notes.map { HitchlessRow(content: .item($0)) },
            metrics: metrics,
            animated: false
        )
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
