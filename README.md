# Hitchless

[日本語](README.ja.md)

Hitchless is a data source for `UICollectionView` that calculates the layout inside cells on a background thread, so that fast scrolling stays smooth even when every cell is complex.

- **An ordinary collection view.** For one column, pass the layout that comes with Hitchless to `UICollectionView`. For grids, sections that scroll sideways and everything else, use Apple's `UICollectionViewCompositionalLayout`.
- **UIKit and SwiftUI.** Use it in both kinds of apps, and mix UIKit cells and SwiftUI views in one list.
- **Little to manage.** It is a diffable data source that also handles the cell width, text size changes and content changes.
- **Sticky rows included.** The one-column layout has sticky rows, shrinking headers and a scroll position that stays put.

It has no third-party dependencies and uses no private API.

![Hitchless scrolls smoothly next to SwiftUI + LazyVStack and Auto Layout + CollectionView, and has the lowest hitch time](docs/hitchless.gif)

<sub>Six flicks on an iPhone 17: the late frames of one measured run, replayed at 1.5× speed. Red marks the moments when a frame was late. See [Benchmarks](#benchmarks) for the numbers and conditions.</sub>

**Requirements:** iOS 18 or later, Swift 6.2 or later (Xcode 26 or later)

## Why

A ProMotion (120 Hz) display needs a new frame about every 8.33 ms. If the app takes longer than that, the previous frame stays on screen and the scroll visibly stutters. This is called a hitch.

SwiftUI with `LazyVStack` and `UICollectionView` with Auto Layout cells both measure text and resolve layout on the main thread each time a new row appears. When rows arrive quickly, that work adds up and misses the deadline.

Hitchless calculates each cell before it is needed, on a background thread, and caches the result. While scrolling, the main thread only assigns the finished frames to cells. The layout of the collection view asks each cell for its height, as with any self-sizing cell, and gets the calculated one at once.

```mermaid
---
config:
  layout: dagre
  flowchart:
    wrappingWidth: 300
---
flowchart LR
    item["<b>HitchlessItem</b><br/>Cell data and layout code"]
    frames["<b>Frames</b><br/>Finished CGRects"]
    cell["<b>HitchlessCell</b><br/>Reused cell"]
    item -->|"Calculated in the background"| frames
    frames -->|"Assigned on the main thread"| cell
    classDef box fill:#dbeafe,stroke:#2563eb,color:#111827
    class item,frames,cell box
```

## Benchmarks

A timeline that mixes posts with polls, league tables, ratings and weather forecasts was flicked six times, once every half second, on an iPhone 17 (iOS 26.0, 120 Hz, Release build) and recorded with the Animation Hitches instrument. A post takes up about 0.4 of the screen. The design and data are the same in all three approaches. Each approach was run six times.

![Benchmark of six quick flicks through a mixed timeline](docs/benchmark-results-en.png)

![A post of the benchmark, and commit and GPU render times](docs/benchmark-analysis-en.png)

<sub>* Complex posts and quick, repeated flicks make the difference easy to see. With plain posts or fewer flicks the gaps were smaller, and LazyVStack was about as smooth as Hitchless. Numbers also vary from session to session.</sub>

<details>
<summary>Numbers and conditions</summary>

| Approach | Average (ms/s) | P90 (ms/s) | P99 (ms/s) | Longest hitch (ms) | Average fps |
| --- | ---: | ---: | ---: | ---: | ---: |
| **Hitchless** | **1.4** | **0.0** | **8.3** | **8.33** | **116.1** |
| Auto Layout + CollectionView | 21.7 | 25.0 | 50.0 | 16.67 | 112.8 |
| SwiftUI + LazyVStack | 144.0 | 202.1 | 335.7 | 37.51 | 100.4 |

- The first three number columns are hitch time ratios: milliseconds of hitching per second of scrolling. Lower is better.
- The benchmark app produces the touches itself, so every run gets the same flicks: 330 pt in 0.03 seconds. When flicks follow each other quickly, iOS speeds the list up from about the fourth one on. On average, the list moved at 15,292 to 15,516 pt/s, depending on the approach.
- Each run starts from a standstill at the top of the list, and the three seconds of flicking are measured. One launch of the app runs all three approaches, after a warm-up run that is not counted. There were six launches, with the order changed from one to the next, and the thermal state was `Nominal` in all of them.
- "Auto Layout + CollectionView" is a `UICollectionView` with `UICollectionViewCompositionalLayout`, `.estimated` heights and cells that measure themselves with Auto Layout. "SwiftUI + LazyVStack" is a `LazyVStack` in a `ScrollView`.
- Average fps comes from `displayed-surfaces-interval`. P90 and P99 come from a one-second window moved in 50 ms steps (246 samples per approach).

</details>

<details>
<summary>Run it on your own device</summary>

1. Open `Benchmark/Benchmark.xcodeproj`, choose your team and a bundle identifier of your own, and run the app once on an unlocked iPhone with Low Power Mode off.
2. Record three launches with all three approaches, and print the table:

```sh
python3 Benchmark/benchmark.py --device <UDID> --bundle-id <your bundle identifier>
```

Use `--flick-interval 1` for one flick per second and `--flick-duration 0.1` for gentler flicks. The benchmark app creates its touches with private API, so do not copy that part into an app you ship. Hitchless itself uses no private API.

</details>

## Installation

In Xcode, choose **File > Add Package Dependencies…** and enter `https://github.com/toyoshin5/Hitchless`. In a `Package.swift`, add:

```swift
.package(url: "https://github.com/toyoshin5/Hitchless", .upToNextMinor(from: "0.2.0"))
```

## Usage

The example below shows a list of notes. The list itself is the same in UIKit and SwiftUI apps. Only the last step differs. `Example/Example.xcodeproj` contains the same code as a small app you can run, together with a screen that mixes three arrangements in one of Apple's layouts and one with sticky rows.

### 1. Describe a cell

Conform your data to `HitchlessItem`. `frames(in:)` returns the height of the cell and the position of everything in it. It runs on a background thread, so only calculate there and never touch a view.

`HitchlessEnvironment` holds what the layout depends on: the width of the cell and the text size. Hitchless reads both from the collection view and calculates again when they change.

```swift
import Hitchless
import UIKit

struct Note: HitchlessItem {
    struct Frames: HitchlessFrames {
        let font: UIFont
        let text: CGRect
        let height: CGFloat
    }

    let id: UUID
    let text: String

    func frames(in environment: HitchlessEnvironment) -> Frames {
        let font = UIFont.preferredFont(
            forTextStyle: .body,
            compatibleWith: UITraitCollection(preferredContentSizeCategory: environment.textSize)
        )
        let width = environment.width - 32
        let height = ceil((text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: .usesLineFragmentOrigin,
            attributes: [.font: font],
            context: nil
        ).height)
        return Frames(
            font: font,
            text: CGRect(x: 16, y: 12, width: width, height: height),
            height: height + 24
        )
    }
}
```

### 2. Make the cell

Subclass `HitchlessCell`. It only assigns the content and the finished frames.

```swift
final class NoteCell: HitchlessCell<Note> {
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.numberOfLines = 0
        // Break lines in the same places as the calculation
        label.lineBreakStrategy = []
        contentView.addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func show(_ note: Note, frames: Note.Frames) {
        label.text = note.text
        label.font = frames.font
        label.frame = frames.text
    }
}
```

### 3. Show the list

`HitchlessDataSource` is a `UICollectionViewDiffableDataSource`. Register the cell, then apply a snapshot whenever the data changes. Cells whose content changed are updated without `reconfigureItems`.

```swift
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
```

`HitchlessListCollectionViewLayout` places full-width rows in one column. Set `alwaysBounceVertical` to `true` with it, so that UIKit keeps the rows clear of the navigation bar even when the list is too short to scroll. For any other arrangement, see [Choosing a layout](#choosing-a-layout).

### 4. Put it on a screen

In a UIKit app, use it like any other view controller, and call `show(_:animated:)` when the data changes.

```swift
let screen = NotesViewController()
screen.onSelect = { [weak navigation] note in
    navigation?.pushViewController(NoteDetailViewController(note: note), animated: true)
}
screen.show(notes, animated: false)
```

In a SwiftUI app, wrap it once. SwiftUI calls `updateUIViewController` whenever the data changes.

```swift
import SwiftUI

struct NotesList: UIViewControllerRepresentable {
    let notes: [Note]
    let onSelect: (Note) -> Void

    func makeUIViewController(context: Context) -> NotesViewController {
        NotesViewController()
    }

    func updateUIViewController(_ screen: NotesViewController, context: Context) {
        screen.onSelect = onSelect
        screen.show(notes, animated: context.transaction.animation != nil)
    }
}

struct NotesScreen: View {
    @State private var notes: [Note] = []
    @State private var path: [Note.ID] = []

    var body: some View {
        NavigationStack(path: $path) {
            NotesList(notes: notes) { path.append($0.id) }
                .ignoresSafeArea()
                .navigationTitle("Notes")
                .navigationDestination(for: Note.ID.self) { id in
                    Text(notes.first { $0.id == id }?.text ?? "")
                }
        }
    }
}
```

## Features

### Choosing a layout

The cells and the data source are the same for every layout. Only the layout you pass to `UICollectionView` differs.

| What you show | Layout |
| --- | --- |
| One column, with or without [sticky rows](#sticky-rows) | `HitchlessListCollectionViewLayout` |
| Grids, sections that scroll sideways, several arrangements in one list | `UICollectionViewCompositionalLayout` |
| One column with swipe actions, drag to reorder, section headers or footers | `UICollectionViewCompositionalLayout` |

Write Apple's layout as usual, and give the cells an `.estimated` height so that they can report the calculated one. This is a grid with two columns:

```swift
let item = NSCollectionLayoutItem(layoutSize: .init(
    widthDimension: .fractionalWidth(1 / 2), heightDimension: .estimated(200)
))
let group = NSCollectionLayoutGroup.horizontal(
    layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(200)),
    repeatingSubitem: item, count: 2
)
let layout = UICollectionViewCompositionalLayout(section: NSCollectionLayoutSection(group: group))
```

Each cell is calculated for its own width, so one cell class works in every section. Decoration views, the delegate and everything else the layout offers work as usual.

### Several kinds of cells

One snapshot can hold items of different types. Register a cell for each type.

```swift
dataSource.register(NoteCell.self) { cell, indexPath, note in
    // What does not change the layout, such as button actions
}
// An ordinary cell, such as one with Auto Layout, that measures itself on the main thread
dataSource.register(UICollectionView.CellRegistration<AdCell, Ad> { cell, _, ad in cell.show(ad) })

snapshot.appendItems([ad])
snapshot.appendItems(notes)
```

### SwiftUI views

Views that appear only a few times, such as a profile or a search field, can be SwiftUI. Their items need no frames.

```swift
enum Header: Identifiable {
    case banner, tabs

    var id: Self { self }
}

// In a view controller
dataSource.register(Header.self, in: self) { header in
    switch header {
    case .banner: BannerView()
    case .tabs: TabsView()
    }
}
```

- The view keeps its state, such as text being typed, even while it is off screen.
- To update the views when their items did not change, call `updateSwiftUIViews()`. In a SwiftUI app, pass it the environment and the transaction of `context`.
- For a SwiftUI view in every row, register a cell with `UIHostingConfiguration` instead. It works, but it is measured on the main thread.

### Sticky rows

With `HitchlessListCollectionViewLayout`, rows can stop at the top of the list, whether they are UIKit cells or SwiftUI views.

```swift
let layout = HitchlessListCollectionViewLayout()
layout.stickyStyle = .stacked
layout.stickyProvider = { item in
    switch item.content as? Header {
    case .banner: .flexible(minimumHeight: 100)
    case .tabs: .fixed
    case nil: .none
    }
}
```

| `Sticky` | Behavior at the top |
| --- | --- |
| `.none` | Scrolls away |
| `.fixed` | Stops and keeps its height |
| `.flexible(minimumHeight:)` | Stops and shrinks to `minimumHeight`. If it is the first row, it also stretches when the list is pulled down |

`stickyStyle` decides what happens when there are several: `.nearest` (the default) lets the next row push the previous one away, and `.stacked` piles them up. A SwiftUI row can read how far it has shrunk or stretched from `@Environment(HitchlessRowStretch.self)`.

Other rows pass underneath, so give sticky rows a background.

### Scroll position

`HitchlessListCollectionViewLayout` also keeps rows where the user sees them:

- **Rows added above:** the rows on screen stay where they are.
- **Opening in the middle:** set `initialItem` to open with that row at the top, for example in a conversation. It stays there when earlier rows are added later.
- **Replacing the list under a header:** call `pinItem(where:)` just before you apply the snapshot to keep a row, such as a tab bar, at the same height on screen. The pin ends when the list is scrolled.
- **Scrolling to a row:** use `scrollToItem(at:at:animated:)` of the collection view. To stop below sticky rows, scroll to the position from `layoutAttributesForItem(at:)` minus `stickyHeight`.

## Limitations

- **Layout is written by hand.** You calculate each `CGRect` yourself, including for right-to-left languages. If your cells are simple or few, `List` or a standard `UICollectionView` is less work.
- **Cells must be allowed to decide their height.** Give them an `.estimated` height. With an `.absolute` or `.fractionalHeight` one, the layout ignores the calculated height. The one-column layout does this for you.
- **Heights far away are estimates.** As with any self-sizing cells, the scroll indicator can move slightly while new cells appear.
- **Insets of the one-column layout.** Call `invalidateLayout()` after you change the top, left or right `contentInset` while the list is shown.
- **SwiftUI views are measured on the main thread.** Use them for a few cells, not for the repeating ones.
- **Long lists.** Snapshots are built and compared on the main thread, which takes longer with more items. With many thousands of items, add them in steps as the user scrolls. `UICollectionViewCompositionalLayout` also places every group of a section again each time a height becomes known, so put about 20 cells in each group when a section holds thousands.
- **Section snapshots.** `apply(_:to:)` does not notice changed content. Use `reconfigureItems` there.
- **`NavigationLink` on iOS 18.** Inside a `UINavigationController`, a `NavigationLink` in a SwiftUI cell is disabled. Use a `Button` and push from the view controller. A SwiftUI `NavigationStack` and iOS 26 or later are not affected.

## License

Hitchless is available under the [MIT License](LICENSE).
