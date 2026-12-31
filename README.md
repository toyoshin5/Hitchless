# Hitchless

[日本語](README.ja.md)

Hitchless is a scrolling list for iOS that calculates row layout on a background thread, so that fast scrolling stays smooth even when every row is complex.

It is built on `UICollectionView`, works in both UIKit and SwiftUI apps, and lets you mix UIKit cells and SwiftUI views in one list. It has no third-party dependencies.

![Hitchless scrolls smoothly next to ScrollView + LazyVStack and UICollectionView with CompositionalLayout and FlowLayout, and has the lowest hitch time](docs/hitchless.gif)

<sub>Five flicks on an iPhone 17: the late frames of one measured run, replayed at double speed. Red marks the moments when a frame was late. See [Benchmarks](#benchmarks) for the numbers and conditions.</sub>

**Requirements:** iOS 18 or later, Swift 6.2 or later (Xcode 26 or later)

## Why

A ProMotion (120 Hz) display needs a new frame about every 8.33 ms. If the app takes longer than that, the previous frame stays on screen and the scroll visibly stutters. This is called a hitch.

`ScrollView + LazyVStack` and `UICollectionView + CompositionalLayout` measure text and resolve layout on the main thread each time a new row appears. When rows arrive quickly, that work adds up and misses the deadline. `FlowLayout` lets you supply the row heights in advance, but the layout inside each row still runs on the main thread.

Hitchless measures each row before it is needed, on a background thread, and caches the result. While scrolling, the main thread only assigns the finished frames to cells.

```mermaid
---
config:
  layout: dagre
  flowchart:
    wrappingWidth: 300
---
flowchart LR
    item["<b>HitchlessItem</b><br/>Row data and layout code"]
    frames["<b>Frames</b><br/>Finished CGRects"]
    cell["<b>UICollectionViewCell</b><br/>Reused cell"]
    item -->|"Calculated in the background"| frames
    frames -->|"Assigned on the main thread"| cell
    classDef box fill:#dbeafe,stroke:#2563eb,color:#111827
    class item,frames,cell box
```

## Benchmarks

A social feed, in which every post shows eight replies, was flicked five times, once per second, on an iPhone 17 (iOS 26.0, 120 Hz, Release build) and recorded with the Animation Hitches instrument. The design and data are the same in all four approaches. Each approach was run three times.

![Benchmark of five flicks on posts with replies](docs/benchmark-results-en.png)

![The benchmark cell, and commit and GPU render times](docs/benchmark-analysis-en.png)

<sub>* Posts with many lines of text to lay out make the difference easy to see. With plain posts the gaps were smaller, and LazyVStack was about as smooth as Hitchless. Numbers also vary from session to session.</sub>

<details>
<summary>Numbers and conditions</summary>

| Approach | Average (ms/s) | P90 (ms/s) | P99 (ms/s) | Longest hitch (ms) | Average fps |
| --- | ---: | ---: | ---: | ---: | ---: |
| **Hitchless** | **6.1** | **16.7** | **33.3** | **8.33** | **116.7** |
| UICollectionView + FlowLayout | 18.3 | 33.3 | 41.7 | 8.34 | 114.5 |
| UICollectionView + CompositionalLayout | 33.9 | 50.0 | 125.0 | 33.34 | 114.4 |
| ScrollView + LazyVStack | 83.9 | 116.7 | 183.4 | 16.67 | 107.1 |

- The first three number columns are hitch time ratios: milliseconds of hitching per second of scrolling. Lower is better.
- The benchmark app produces the touches itself, so every run gets the same flicks: 330 pt in 0.03 seconds. The list then moved at 8,083 to 10,071 pt/s on average, depending on the approach.
- Each run starts from a standstill at the top of the list, and the five seconds of flicking are measured. The four approaches took turns for three rounds, and the thermal state was `Nominal` in all twelve runs. One Hitchless recording was incomplete and was repeated right away.
- Average fps comes from `displayed-surfaces-interval`. P90 and P99 come from a one-second window moved in 50 ms steps (about 240 samples per approach).
- FlowLayout was given exact row heights, measured for all 600 rows before scrolling started. That time is not part of the result. Its cell is the same Auto Layout cell as in the CompositionalLayout version.

</details>

<details>
<summary>Run it on your own device</summary>

1. Open `Benchmark/Benchmark.xcodeproj`, choose your team and a bundle identifier of your own, and run the app once on an unlocked iPhone with Low Power Mode off.
2. Record the four approaches, three times each, and print the table:

```sh
python3 Benchmark/benchmark.py --device <UDID> --bundle-id <your bundle identifier>
```

Use `--replies 0` for plain posts and `--flick-duration 0.1` for gentler flicks. The benchmark app creates its touches with private API, so do not copy that part into an app you ship. Hitchless itself uses no private API.

</details>

## Installation

In Xcode, choose **File > Add Package Dependencies…** and enter `https://github.com/toyoshin5/Hitchless`. In a `Package.swift`, add:

```swift
.package(url: "https://github.com/toyoshin5/Hitchless", from: "0.1.0")
```

## Usage

The example below shows a list of notes. The list itself is the same in UIKit and SwiftUI apps. Only the last step differs. `Example/Example.xcodeproj` contains the same code as a small app you can run, with a UIKit tab, a SwiftUI tab and a tab with sticky rows.

### 1. Describe a row

Conform your row data to `HitchlessItem`. `frames(with:)` returns the height of the row and the position of everything in it. It runs on a background thread, so only calculate there and never touch a view.

`Metrics` holds whatever the layout depends on. When it changes, Hitchless calculates the rows again. Include the text size to support Dynamic Type.

```swift
import Hitchless
import UIKit

struct Note: HitchlessItem {
    struct Metrics: Equatable, Sendable {
        let width: CGFloat
        let textSize: UIContentSizeCategory

        var font: UIFont {
            .preferredFont(
                forTextStyle: .body,
                compatibleWith: UITraitCollection(preferredContentSizeCategory: textSize)
            )
        }
    }

    struct Frames: HitchlessItemFrames {
        let font: UIFont
        let text: CGRect
        let rowHeight: CGFloat
    }

    let id: UUID
    let text: String

    func frames(with metrics: Metrics) -> Frames {
        let width = metrics.width - 32
        let height = ceil((text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: .usesLineFragmentOrigin,
            attributes: [.font: metrics.font],
            context: nil
        ).height)
        return Frames(
            font: metrics.font,
            text: CGRect(x: 16, y: 12, width: width, height: height),
            rowHeight: height + 24
        )
    }
}
```

To use several cell designs in one list, make the item an `enum` and register a cell for each case.

### 2. Make a cell

The cell only assigns the finished frames.

```swift
final class NoteCell: UICollectionViewCell {
    private let label = UILabel()
    private var frames: Note.Frames?

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.numberOfLines = 0
        // Break lines in the same places as the calculation
        label.lineBreakStrategy = []
        contentView.addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ note: HitchlessPreparedItem<Note>) {
        label.text = note.item.text
        label.font = note.frames.font
        frames = note.frames
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = frames?.text ?? .zero
    }
}
```

### 3. Show the list

`HitchlessDataSource` works like a diffable data source: give it the rows you want to see, and it finds the differences. Pass `nil` as the metrics until the width is known.

```swift
final class NotesViewController: UIViewController, UICollectionViewDelegate {
    var onSelect: (Note) -> Void = { _ in }

    private let cell = UICollectionView.CellRegistration<NoteCell, HitchlessPreparedItem<Note>> { cell, _, note in
        cell.show(note)
    }
    private lazy var list = HitchlessCollectionView(in: self)
    private lazy var dataSource = HitchlessDataSource<Note>(collectionView: list) { [cell] list, indexPath, note in
        list.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: note)
    }
    private var notes: [Note] = []
    private var metrics: Note.Metrics?

    override func viewDidLoad() {
        super.viewDidLoad()
        list.frame = view.bounds
        list.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        list.delegate = self
        view.addSubview(list)
    }

    // Called when the width is first known, and when the width or the text size changes
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if metrics != currentMetrics {
            show(notes, animated: false)
        }
    }

    private var currentMetrics: Note.Metrics? {
        guard list.rowWidth > 0 else { return nil }
        return .init(width: list.rowWidth, textSize: traitCollection.preferredContentSizeCategory)
    }

    func show(_ notes: [Note], animated: Bool) {
        self.notes = notes
        metrics = currentMetrics
        dataSource.setRows(
            notes.map { HitchlessRow(content: .item($0)) },
            metrics: metrics,
            animated: animated
        )
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if let note = dataSource.item(at: indexPath)?.item {
            onSelect(note)
        }
    }
}
```

The `delegate` of the collection view is yours to use.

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

### SwiftUI rows

Views that appear only a few times, such as a profile or a search field, can be SwiftUI. The row holds only an `id`, and `swiftUIProvider` returns the view for it.

```swift
let dataSource = HitchlessDataSource<Note>(collectionView: list) { list, indexPath, note in
    list.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: note)
} swiftUIProvider: { id in
    switch id {
    case "banner": BannerView()
    case "tabs": TabsView()
    default: EmptyView()
    }
}

let rows: [HitchlessRow<Note>] = [
    HitchlessRow(content: .swiftUI(id: "banner"), sticky: .flexible(minimumHeight: 100)),
    HitchlessRow(content: .swiftUI(id: "tabs"), sticky: .fixed)
] + notes.map { HitchlessRow(content: .item($0)) }
```

- As long as you keep passing the same `id`, the row keeps its state, such as text being typed, even while it is off screen.
- `setRows` asks for the views again. To update only the views, call `reconfigureSwiftUIRows()`.
- In a SwiftUI app, set `dataSource.environment = context.environment` before `setRows` to pass the environment on, and pass `context.transaction` to `setRows` to animate changes inside the rows.

### Sticky rows

Any row can stop at the top of the list, whether it is a UIKit cell or a SwiftUI view.

| `sticky` | Behavior at the top |
| --- | --- |
| `.none` | Scrolls away |
| `.fixed` | Stops and keeps its height |
| `.flexible(minimumHeight:)` | Stops and shrinks to `minimumHeight`. If it is the first row, it also stretches when the list is pulled down |

`HitchlessConfiguration.stickyStyle` decides what happens when there are several: `.nearest` lets the next row push the previous one away, and `.stacked` piles them up. A SwiftUI row can read how far it has shrunk or stretched from `@Environment(HitchlessRowStretch.self)`.

Other rows pass underneath, so give sticky rows a background.

### Scroll position

- **Rows added above:** the rows on screen stay where they are.
- **Opening in the middle:** pass `initialID` to `setRows` to open with that row at the top, for example in a conversation. It stays there when earlier rows are added later.
- **Replacing the list under a header:** call `dataSource.pinRow(where:)` just before `setRows` to keep a row, such as a tab bar, at the same height on screen. The pin ends when the user scrolls.
- **Scrolling to a row:** use `dataSource.frame(ofRow:)` with `setContentOffset(_:animated:)`. Subtract `dataSource.stickyHeight` to avoid sticky rows.

## Configuration

Pass a `HitchlessConfiguration` to `HitchlessCollectionView(in:configuration:)`.

| Property | Default | Meaning |
| --- | --- | --- |
| `pageSize` | `30` | Number of rows to prepare at a time |
| `preparationDistance` | `4200` | Prepare the next rows when less than this height is left below |
| `stickyStyle` | `.nearest` | How several sticky rows overlap |

Hitchless has no setting for spacing or separators. Include them in `rowHeight` and draw them in the cell. Use `contentInset` for space around the list. To keep rows readable on a wide screen, widen the left and right insets.

## Limitations

- **Layout is written by hand.** You calculate each `CGRect` yourself, including for right-to-left languages. If your rows are simple or few, `List` or a standard `UICollectionView` is less work.
- **One vertical column.** Grids, horizontal lists and multiple sections are not supported, and neither are swipe actions or drag to reorder.
- **No jumping to distant rows.** Rows are prepared from the top, so `frame(ofRow:)` returns `nil` for a row that is not prepared yet. Only `initialID` can open far down the list.
- **Large insertions above.** If so many rows are inserted above that the visible row falls outside the prepared rows, the scroll position is not kept.
- **SwiftUI rows are measured on the main thread.** Use them for a few rows, not for the repeating ones.
- **`NavigationLink` on iOS 18.** Inside a `UINavigationController`, a `NavigationLink` in a SwiftUI row is disabled. Use a `Button` and push from the view controller. A SwiftUI `NavigationStack` and iOS 26 or later are not affected.

## License

Hitchless is available under the [MIT License](LICENSE).
