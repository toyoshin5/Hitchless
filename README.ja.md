# Hitchless

[English](README.md)

Hitchless は、長く複雑な一覧でも滑らかにスクロールできる iOS 向けのリスト表示ライブラリです。各行の高さと部品の座標をバックグラウンドスレッドで計算しておき、スクロール中のメインスレッドは計算済みの座標をセルへ代入するだけにします。

`UICollectionView` を基盤としており、UIKit と SwiftUI のどちらのアプリでも利用できます。外部ライブラリへの依存はありません。

![Hitchless と ScrollView + LazyVStack、UICollectionView（CompositionalLayout と FlowLayout）のスクロール比較。Hitchless の引っかかりが最も少ない](docs/hitchless.gif)

<sub>iPhone 17 で 6 回弾いた計測 1 回分の引っかかりを、1.5 倍の速さで再現しています。赤い印は、フレームが間に合わなかった瞬間です。数値と条件は[パフォーマンス](#パフォーマンス)をご覧ください。</sub>

- iOS 18 以上
- Swift 6.2 以上（Xcode 26 以上）

## 背景

120 Hz のディスプレイでは、約 8.33 ms ごとに次のフレームを用意する必要があります。間に合わなければ直前のフレームが画面に残り、スクロールの引っかかり（ヒッチ）として現れます。

`ScrollView + LazyVStack` や `UICollectionView + CompositionalLayout` では、新しい行が画面に入るたびに、文字の計測と制約の解決がメインスレッドで行われます。複雑な行が次々と現れる高速スクロールでは、この計算が締切を超えやすくなります。`FlowLayout` には行の高さを先に計算して渡せますが、行の中の配置はメインスレッドに残ります。

Hitchless は、この計算を行が画面に入る前に済ませます。

```mermaid
---
config:
  layout: dagre
  flowchart:
    wrappingWidth: 300
---
flowchart LR
    item["<b>HitchlessItem</b><br/>行データと配置計算"]
    frames["<b>Frames</b><br/>計算済みの CGRect"]
    cell["<b>UICollectionViewCell</b><br/>再利用セル"]
    item -->|"バックグラウンドで計算"| frames
    frames -->|"メインスレッドで代入"| cell
    classDef box fill:#dbeafe,stroke:#2563eb,color:#111827
    class item,frames,cell box
```

## パフォーマンス

投票、順位表、お店の評価、天気予報の付いた投稿が混ざる SNS 風の一覧を、実機の iPhone 17（iOS 26.0 / 120 Hz / Release ビルド）で 0.5 秒に 1 回、6 回弾き、Instruments の Animation Hitches で記録しました。1 件の投稿の高さは画面の約 0.4 倍です。デザインとデータは 4 方式で共通です。計測は方式ごとに 3 回です。

![いろいろな投稿が混ざった一覧を 6 回弾いたときの比較](docs/benchmark-results.png)

![計測した投稿と Commit / GPU Render 内訳](docs/benchmark-analysis.png)

<sub>※ 複雑な投稿を続けて速く弾く、差の出やすい条件です。シンプルな投稿や、弾く回数が少ないときは差が縮まり、LazyVStack は Hitchless と同じくらい滑らかでした。数値は計測日によっても変わります。</sub>

<details>
<summary>詳細数値と計測条件</summary>

| 方式 | 平均 (ms/s) | P90 (ms/s) | P99 (ms/s) | 最長のヒッチ (ms) | 平均 FPS |
| --- | ---: | ---: | ---: | ---: | ---: |
| **Hitchless** | **7.4** | **16.7** | **23.2** | **8.34** | **117.6** |
| UICollectionView + FlowLayout | 12.5 | 16.7 | 41.7 | 16.67 | 115.1 |
| UICollectionView + CompositionalLayout | 19.9 | 25.0 | 43.1 | 16.67 | 114.5 |
| ScrollView + LazyVStack | 151.6 | 251.7 | 355.6 | 37.51 | 100.2 |

- 平均・P90・P99 は、スクロール 1 秒あたりに引っかかった時間（Hitch Time Ratio）です。小さいほど滑らかです。
- 指の操作は計測用アプリが再現するため、毎回同じです。1 回のフリックで、330 pt を 0.03 秒で動かします。続けて速く弾くと、iOS は 4 回目あたりから一覧を加速させます。一覧が動いた速さは、方式によって平均 15,363〜15,489 pt/s でした。
- 各回とも、一覧の先頭で止まった状態から弾き始め、6 回弾く 3 秒間を計測しました。アプリを 1 回起動するごとに、集計に含めない準備の 1 回と、4 方式を 1 回ずつ実行しています。起動は 3 回で、方式の順番は毎回変えました。3 回とも Thermal State は `Nominal` でした。
- Hitchless の `preparationDistance` は 20,000 pt にしています。既定の 4,200 pt では、最後のほうのフリックが、準備の終わった行の端に追いつくことがあります。
- Hitchless と FlowLayout の差は小さめです。1 回ごとの値は、Hitchless が 5.6〜8.3 ms/s、FlowLayout が 8.3〜16.7 ms/s でした。
- 平均 FPS は `displayed-surfaces-interval` から、P90 と P99 は 1 秒の区間を 50 ms ずつずらした集計（方式ごとに 123 サンプル）から算出しました。
- FlowLayout には、スクロール開始前に全 600 行を計測した正確な高さを渡しています。この計測時間は結果に含みません。セルは CompositionalLayout と同じ Auto Layout のセルです。

</details>

<details>
<summary>手元の実機で計測する</summary>

1. `Benchmark/Benchmark.xcodeproj` を開き、チームと自分用の Bundle Identifier を設定します。ロックを解除し、低電力モードをオフにした iPhone で、アプリを一度実行します。
2. 次のコマンドで、4 方式を続けて実行する起動を 3 回記録し、結果の表を出力します。

```sh
python3 Benchmark/benchmark.py --device <UDID> --bundle-id <Bundle Identifier>
```

`--flick-interval 1` で 1 秒に 1 回、`--flick-duration 0.1` でゆっくりしたフリックになります。計測用アプリは指の操作の再現に非公開 API を使っているため、その部分を配布するアプリに使わないでください。Hitchless 本体は非公開 API を使っていません。

</details>

## 導入

Xcode の **File > Add Package Dependencies…** で `https://github.com/toyoshin5/Hitchless` を入力します。`Package.swift` に書く場合は次のとおりです。

```swift
.package(url: "https://github.com/toyoshin5/Hitchless", from: "0.1.0")
```

## 使い方

メモの一覧を例に説明します。一覧そのものの作り方は UIKit のアプリでも SwiftUI のアプリでも同じで、最後の手順だけが異なります。同じコードを `Example/Example.xcodeproj` で実行できます。UIKit、SwiftUI、上端に固定する行の 3 つのタブがあります。

### 1. 行を定義する

行のデータを `HitchlessItem` に準拠させます。`frames(with:)` では、行の高さと、中に並べる部品の座標を返します。バックグラウンドスレッドから呼ばれるため、ビューには触れずに計算だけを行います。

`Metrics` には、レイアウトに影響する条件を入れます。値が変わると、Hitchless が行を計算し直します。文字サイズを入れておくと Dynamic Type に対応できます。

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

1 つの一覧で複数のデザインのセルを使う場合は、行のデータを `enum` にし、ケースごとにセルを登録します。

### 2. セルを作る

セルは、計算済みの座標を代入するだけです。

```swift
final class NoteCell: UICollectionViewCell {
    private let label = UILabel()
    private var frames: Note.Frames?

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.numberOfLines = 0
        // 計算と同じ位置で折り返す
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

### 3. 一覧を表示する

`HitchlessDataSource` は Diffable Data Source と同じ考え方で動きます。表示したい行をすべて渡すと、前回との差分を反映します。幅が決まるまでは `metrics` に `nil` を渡します。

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

    // 幅が決まったときと、幅や文字サイズが変わったときに呼ばれる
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

コレクションビューの `delegate` は自由に使えます。

### 4. 画面に置く

UIKit のアプリでは、通常のビューコントローラと同じように使います。データが変わったら `show(_:animated:)` を呼びます。

```swift
let screen = NotesViewController()
screen.onSelect = { [weak navigation] note in
    navigation?.pushViewController(NoteDetailViewController(note: note), animated: true)
}
screen.show(notes, animated: false)
```

SwiftUI のアプリでは、一度だけラップします。データが変わるたびに、SwiftUI が `updateUIViewController` を呼びます。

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

## 機能

### SwiftUI の行

プロフィールや検索欄のように数の少ない要素は、SwiftUI で作れます。行が持つのは `id` だけで、ビューは `swiftUIProvider` が返します。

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

- 同じ `id` を渡し続けているあいだは、行が画面の外にあっても、入力中の文字などの状態が保たれます。
- `setRows` を呼ぶと、ビューも受け取り直します。ビューだけを更新したいときは `reconfigureSwiftUIRows()` を呼びます。
- SwiftUI のアプリでは、`setRows` の前に `dataSource.environment = context.environment` を設定すると環境値を引き継げます。`context.transaction` を `setRows` に渡すと、行の中の変化もアニメーションします。

### 上端に固定する行

UIKit のセルでも SwiftUI のビューでも、どの行でも一覧の上端に固定できます。

| `sticky` | 上端に来たときの動き |
| --- | --- |
| `.none` | そのまま流れる |
| `.fixed` | 高さを保って止まる |
| `.flexible(minimumHeight:)` | 止まって `minimumHeight` まで縮む。先頭の行なら、一覧を引き下げたときに伸びる |

固定する行が複数あるときの動きは `HitchlessConfiguration.stickyStyle` で選びます。`.nearest` は次の行が前の行を押し出し、`.stacked` は上から積み重ねます。縮んだ量や伸びた量は、SwiftUI の行の中で `@Environment(HitchlessRowStretch.self)` から読み取れます。

固定した行の下をほかの行が通るため、背景を付けてください。

### スクロール位置

- **上に行が増えたとき**: 画面に見えている行の位置を保ちます。
- **途中から開くとき**: 会話の途中などから開く場合は、`setRows` に `initialID` を渡すと、その行が上端に来た状態で開きます。あとから上に行が増えても位置を保ちます。
- **ヘッダーの下を差し替えるとき**: `setRows` の直前に `dataSource.pinRow(where:)` を呼ぶと、タブの行などを画面上の同じ高さに留められます。ユーザーがスクロールすると解除されます。
- **特定の行へ移動するとき**: `dataSource.frame(ofRow:)` と `setContentOffset(_:animated:)` を使います。固定した行に隠れないように、`dataSource.stickyHeight` を引いてください。

## 設定

`HitchlessCollectionView(in:configuration:)` に `HitchlessConfiguration` を渡します。

| プロパティ | 既定値 | 内容 |
| --- | --- | --- |
| `pageSize` | `30` | 1 回に準備する行数 |
| `preparationDistance` | `4200` | 下に残る高さがこの値を下回ったら、次の行を準備する |
| `stickyStyle` | `.nearest` | 固定する行が複数あるときの重なり方 |

行の間隔や区切り線の設定はありません。`rowHeight` に含めて、セルの中で描いてください。一覧の周囲の余白には `contentInset` を使います。広い画面で行を読みやすい幅に収めたいときは、左右の値を大きくしてください。

## 制約

- **レイアウトは手で書く**: 右から左へ書く言語への対応も含めて、部品ごとの `CGRect` を自分で計算します。行が単純な場合や少ない場合は、`List` や標準の `UICollectionView` のほうが簡潔です。
- **縦 1 列だけ**: グリッド、横スクロール、複数のセクション、スワイプ操作、ドラッグでの並べ替えには対応していません。
- **遠くの行へは直接移動できない**: 行は上から順に準備するため、準備前の行に対して `frame(ofRow:)` は `nil` を返します。離れた行から開けるのは `initialID` を指定したときだけです。
- **上に大量の行を追加したとき**: 見えている行が準備済みの範囲から外れるほど追加すると、スクロール位置は保たれません。
- **SwiftUI の行はメインスレッドで計測する**: 繰り返し並ぶ行には使わず、少数の行にとどめてください。
- **iOS 18 の `NavigationLink`**: `UINavigationController` の中では、SwiftUI の行に置いた `NavigationLink` が押せません。`Button` にして、ビューコントローラから遷移してください。SwiftUI の `NavigationStack` の中や iOS 26 以上では問題ありません。

## ライセンス

[MIT License](LICENSE) で公開しています。
