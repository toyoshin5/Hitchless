# Hitchless

[English](README.md)

Hitchless は、セルの中のレイアウトをバックグラウンドスレッドで計算する、`UICollectionView` 用のライブラリです。セルが複雑でも、スクロールの滑らかさを保ちます。

![Hitchless、SwiftUI + LazyVStack、Auto Layout + CollectionView のスクロール比較。](docs/hitchless.gif)

<sub>数値と条件は[パフォーマンス](#パフォーマンス)をご覧ください</sub>

- iOS 18 以上
- Swift 6.2 以上（Xcode 26 以上）

## 背景

120 Hz のディスプレイでは、約 8.33 ms ごとに次のフレームを用意する必要があります。間に合わなければ直前のフレームが画面に残り、スクロールの引っかかり（ヒッチ）として現れます。

SwiftUI の `LazyVStack` でも、Auto Layout のセルを使う `UICollectionView` でも、新しい行が画面に入るたびに、文字の計測と配置の計算がメインスレッドで行われます。そのため、複雑な行が次々と現れるスクロールでは、この計算が締切を超えやすくなります。

Hitchless は、各セルの計算をバックグラウンドスレッドで先に済ませることで、メインスレッドでのレイアウト時は計算済みの座標をセルに代入するため、パフォーマンスが大幅に向上します。

```mermaid
---
config:
  layout: dagre
  flowchart:
    wrappingWidth: 300
---
flowchart LR
    item["<b>HitchlessItem</b><br/>セルのデータと配置計算"]
    frames["<b>Frames</b><br/>計算済みの CGRect"]
    cell["<b>HitchlessCell</b><br/>再利用セル"]
    item -->|"バックグラウンドで計算"| frames
    frames -->|"メインスレッドで代入"| cell
    classDef box fill:#dbeafe,stroke:#2563eb,color:#111827
    class item,frames,cell box
```

## パフォーマンス

投票、順位表、お店の評価、天気予報の付いた投稿が混ざる SNS 風の一覧を、実機の iPhone 17（iOS 26.0 / 120 Hz / Release ビルド）で 0.5 秒に 1 回、6 回弾き、Instruments の Animation Hitches で記録しました。1 件の投稿の高さは画面の約 0.4 倍です。デザインとデータは 3 方式で共通です。計測は方式ごとに 6 回です。

![いろいろな投稿が混ざった一覧を 6 回弾いたときの比較](docs/benchmark-results.png)

![計測した投稿と Commit / GPU Render 内訳](docs/benchmark-analysis.png)

<details>
<summary>詳細数値と計測条件</summary>

| 方式 | 平均 (ms/s) | P90 (ms/s) | P99 (ms/s) | 最長のヒッチ (ms) | 平均 FPS |
| --- | ---: | ---: | ---: | ---: | ---: |
| **Hitchless** | **1.4** | **0.0** | **8.3** | **8.33** | **116.1** |
| Auto Layout + CollectionView | 21.7 | 25.0 | 50.0 | 16.67 | 112.8 |
| SwiftUI + LazyVStack | 144.0 | 202.1 | 335.7 | 37.51 | 100.4 |

- 平均・P90・P99 は、スクロール 1 秒あたりに引っかかった時間（Hitch Time Ratio）です。小さいほど滑らかです。
- 指の操作は計測用アプリが再現するため、毎回同じです。1 回のフリックで、330 pt を 0.03 秒で動かします。続けて速く弾くと、iOS は 4 回目あたりから一覧を加速させます。一覧が動いた速さは、方式によって平均 15,292〜15,516 pt/s でした。
- 「Auto Layout + CollectionView」は、`UICollectionViewCompositionalLayout` を使い、高さを `.estimated` にして、Auto Layout のセルに自分の高さを計測させたものです。「SwiftUI + LazyVStack」は、`ScrollView` の中に `LazyVStack` を置いたものです。
- 平均 FPS は `displayed-surfaces-interval` から、P90 と P99 は 1 秒の区間を 50 ms ずつずらした集計（方式ごとに 246 サンプル）から算出しました。

</details>

<details>
<summary>手元の実機で計測する</summary>

1. `Benchmark/Benchmark.xcodeproj` を開き、チームと自分用の Bundle Identifier を設定します。ロックを解除し、低電力モードをオフにした iPhone で、アプリを一度実行します。
2. 次のコマンドで、3 方式を続けて実行する起動を 3 回記録し、結果の表を出力します。

```sh
python3 Benchmark/benchmark.py --device <UDID> --bundle-id <Bundle Identifier>
```

`--flick-interval 1` で 1 秒に 1 回、`--flick-duration 0.1` でゆっくりしたフリックになります。計測用アプリは指の操作の再現に非公開 API を使っているため、その部分を配布するアプリに使わないでください。Hitchless 本体は非公開 API を使っていません。

</details>

## 導入

Xcode の **File > Add Package Dependencies…** で `https://github.com/toyoshin5/Hitchless` を入力します。`Package.swift` に書く場合は次のとおりです。

```swift
.package(url: "https://github.com/toyoshin5/Hitchless", .upToNextMinor(from: "0.2.0"))
```

## 使い方

メモの一覧を例に説明します。一覧そのものの作り方は UIKit のアプリでも SwiftUI のアプリでも同じで、最後の手順だけが異なります。同じコードを `Example/Example.xcodeproj` で実行できます。Apple 標準のレイアウトで 3 種類の並べ方を混ぜた画面と、上端に固定する行の画面も入っています。

### 1. セルの内容を定義する

データを `HitchlessItem` に準拠させます。`frames(in:)` では、セルの高さと、中に並べる部品の座標をframeレイアウト方式で配置します。

`HitchlessEnvironment` には、レイアウトに影響する条件として、セルの幅と文字サイズが入っています。どちらも Hitchless がコレクションビューから読み取り、変わったときは計算し直します。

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

### 2. セルを作る

`HitchlessCell` を継承します。セルは、内容と計算済みの座標を代入するだけです。

```swift
final class NoteCell: HitchlessCell<Note> {
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.numberOfLines = 0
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

### 3. 一覧を表示する

`HitchlessDataSource` は `UICollectionViewDiffableDataSource` です。セルを登録し、データが変わるたびにスナップショットを適用します。内容が変わったセルは、`reconfigureItems` を呼ばなくても更新されます。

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

`HitchlessListCollectionViewLayout` は、横幅いっぱいの行を縦 1 列に並べます。あわせて `alwaysBounceVertical` を `true` にしてください。行が少なくスクロールできないときも、UIKit が行をナビゲーションバーに重ならない位置に置きます。ほかの並べ方は[レイアウトの選び方](#レイアウトの選び方)をご覧ください。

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

### レイアウトの選び方

上記のサンプルコードはより軽量な独自のHitchlessListCollectionViewLayoutを使用していますが、
複雑なレイアウトを採用する場合はUICollectionViewCompositionalLayoutをはじめとするAppleの標準的なレイアウトを使用することも可能です。

Apple 標準のレイアウトは通常どおりに書き、セルの高さを `.estimated` にします。計算済みの高さがセルから伝わります。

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

計算はセルごとの幅に合わせて行うため、同じセルをどのセクションでも使えます。装飾ビューや `delegate` など、レイアウトの機能も通常どおり使えます。

### 複数の種類のセル

1 つのスナップショットに、型の違うデータを混ぜられます。セルは型ごとに登録します。

```swift
dataSource.register(NoteCell.self) { cell, indexPath, note in
    // ボタンの動作など、レイアウトに影響しない設定
}
// Auto Layout などの通常のセル。メインスレッドで自分の高さを計測する
dataSource.register(UICollectionView.CellRegistration<AdCell, Ad> { cell, _, ad in cell.show(ad) })

snapshot.appendItems([ad])
snapshot.appendItems(notes)
```

### SwiftUI のビュー

軽量化には寄与しませんが、出現頻度の低いセルには、SwiftUIを使用しても構いません。

```swift
enum Header: Identifiable {
    case banner, tabs

    var id: Self { self }
}

// ViewControllerの中で
dataSource.register(Header.self, in: self) { header in
    switch header {
    case .banner: BannerView()
    case .tabs: TabsView()
    }
}
```

- 画面の外にあるあいだも、入力中の文字などの状態が保たれます。
- データはそのままでビューだけを更新したいときは、`updateSwiftUIViews()` を呼びます。SwiftUI のアプリでは、`context` の環境値とトランザクションを渡してください。

### 上端に固定する行

`HitchlessListCollectionViewLayout` では、行を一覧の上端に固定できます。UIKit のセルも SwiftUI のビューも固定できます。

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

| `Sticky` | 上端に来たときの動き |
| --- | --- |
| `.none` | そのまま流れる |
| `.fixed` | 高さを保って止まる |
| `.flexible(minimumHeight:)` | 止まって `minimumHeight` まで縮む。先頭の行なら、一覧を引き下げたときに伸びる |

固定する行が複数あるときの動きは `stickyStyle` で選びます。`.nearest`（既定値）は次の行が前の行を押し出し、`.stacked` は上から積み重ねます。縮んだ量や伸びた量は、SwiftUI の行の中で `@Environment(HitchlessRowStretch.self)` から読み取れます。

固定した行の下をほかの行が通るため、背景を付けてください。

### スクロール位置

 `HitchlessListCollectionViewLayout` は、見えている行の位置も保ちます。

- **上に行が増えたとき**: 画面に見えている行の位置を保ちます。
- **途中から開くとき**: 会話の途中などから開く場合は、`initialItem` を設定すると、その行が上端に来た状態で開きます。あとから上に行が増えても位置を保ちます。
- **ヘッダーの下を差し替えるとき**: スナップショットを適用する直前に `pinItem(where:)` を呼ぶと、タブの行などを画面上の同じ高さに留められます。一覧がスクロールすると解除されます。
- **特定の行へ移動するとき**: コレクションビューの `scrollToItem(at:at:animated:)` を使います。固定した行に隠れないようにするには、`layoutAttributesForItem(at:)` の位置から `stickyHeight` を引いた位置へ移動してください。

## 制約

- **レイアウトは手で書く**: Manual Layoutであるため、右から左へ書く言語への対応も含めて、部品ごとの `CGRect` を自分で計算します。セルが単純な場合やAutoLayoutを使用したい場合は標準の `UICollectionView` のほうが簡潔です。
- **高さはセルに任せる**: セルの高さは `.estimated` にしてください。`.absolute` や `.fractionalHeight` にすると、計算した高さは使われません。縦 1 列のレイアウトでは、この設定は不要です。
- **縦 1 列のレイアウトの余白**: 表示中に `contentInset` の上、左、右を変えたときは、`invalidateLayout()` を呼んでください。
- **SwiftUI のビューはメインスレッドで計測する**: 繰り返し並ぶセルには使わず、少数のセルにとどめてください。
- **とても長いCollectionViewの場合**:`HitchlessListCollectionViewLayout`では問題ありませんが、`UICollectionViewCompositionalLayout` は、セルの高さが決まるたびにセクション内のグループをすべて並べ直します。1 つのセクションに数千件を入れるときは、20 件ほどを 1 つのグループにまとめてください。
- **セクション単位のスナップショット**: `apply(_:to:)` では内容の変化を検出しません。`reconfigureItems` を使ってください。
- **iOS 18 の `NavigationLink`**: `UINavigationController` の中では、SwiftUI のセルに置いた `NavigationLink` が押せません。`Button` にして、ビューコントローラから遷移してください。SwiftUI の `NavigationStack` の中や iOS 26 以上では問題ありません。

## ライセンス

[MIT License](LICENSE) で公開しています。
