# Hitchless

[English](README.md)

Hitchless は、セルの中のレイアウトをバックグラウンドスレッドで計算する、`UICollectionView` 用のデータソースです。セルが複雑でも、速いスクロールの滑らかさを保ちます。

- **どんな並べ方にも使える**: 縦 1 列、グリッド、横スクロールのセクションなど、`UICollectionViewCompositionalLayout` をはじめとする Apple 標準のレイアウトと組み合わせられます。
- **UIKit でも SwiftUI でも**: どちらのアプリでも利用でき、1 つの一覧に UIKit のセルと SwiftUI のビューを混ぜられます。
- **管理するものが少ない**: Diffable Data Source として動き、セルの幅、文字サイズ、内容の変化にも対応します。
- **上端に固定する行**: 縦 1 列の専用リストも付いています。行の固定、縮むヘッダー、スクロール位置の維持ができます。

外部ライブラリへの依存はなく、非公開 API も使っていません。

![Hitchless と ScrollView + LazyVStack、UICollectionView（CompositionalLayout と FlowLayout）のスクロール比較。Hitchless の引っかかりが最も少ない](docs/hitchless.gif)

<sub>iPhone 17 で 6 回弾いた計測 1 回分の引っかかりを、1.5 倍の速さで再現しています。赤い印は、フレームが間に合わなかった瞬間です。数値と条件は[パフォーマンス](#パフォーマンス)をご覧ください。</sub>

- iOS 18 以上
- Swift 6.2 以上（Xcode 26 以上）

## 背景

120 Hz のディスプレイでは、約 8.33 ms ごとに次のフレームを用意する必要があります。間に合わなければ直前のフレームが画面に残り、スクロールの引っかかり（ヒッチ）として現れます。

`ScrollView + LazyVStack` や `UICollectionView + CompositionalLayout` では、新しい行が画面に入るたびに、文字の計測と制約の解決がメインスレッドで行われます。複雑な行が次々と現れる高速スクロールでは、この計算が締切を超えやすくなります。`FlowLayout` には行の高さを先に計算して渡せますが、行の中の配置はメインスレッドに残ります。

Hitchless は、各セルの計算をバックグラウンドスレッドで先に済ませ、結果を保存しておきます。スクロール中のメインスレッドは、計算済みの座標をセルに代入するだけです。レイアウトは、自分で高さを決めるセルと同じ手順で各セルに高さを尋ね、計算済みの値をすぐに受け取ります。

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
- 表、グラフ、動画は、バージョン 0.1.0 で `preparationDistance` を 20,000 pt にして計測したものです。バージョン 0.2.0 でも、後日同じ方法で計測し、順位は変わりませんでした。Hitchless 8.3 ms/s（112.0 fps）、FlowLayout 14.8（110.0）、CompositionalLayout 16.2（109.1）、LazyVStack 126.5（98.6）です。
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
.package(url: "https://github.com/toyoshin5/Hitchless", .upToNextMinor(from: "0.2.0"))
```

## 使い方

メモの一覧を例に説明します。一覧そのものの作り方は UIKit のアプリでも SwiftUI のアプリでも同じで、最後の手順だけが異なります。同じコードを `Example/Example.xcodeproj` で実行できます。3 種類の並べ方を混ぜた画面と、上端に固定する行の画面も入っています。

### 1. セルの内容を定義する

データを `HitchlessItem` に準拠させます。`frames(in:)` では、セルの高さと、中に並べる部品の座標を返します。バックグラウンドスレッドから呼ばれるため、ビューには触れずに計算だけを行います。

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
        // 計算と同じ位置で折り返す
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
        collectionViewLayout: UICollectionViewCompositionalLayout(section: .rows())
    )
    private lazy var dataSource = HitchlessDataSource<Int>(collectionView: list)

    override func viewDidLoad() {
        super.viewDidLoad()
        list.autoresizingMask = [.flexibleWidth, .flexibleHeight]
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

`.rows()` は、横幅いっぱいのセルを縦に並べる、標準の `NSCollectionLayoutSection` を返す補助関数です。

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

### いろいろな並べ方

コレクションビューのレイアウトは自由に選べます。計算はセクションごとの幅に合わせて行うため、同じセルをどのセクションでも使えます。

```swift
let layout = UICollectionViewCompositionalLayout { index, _ in
    switch index {
    case 0: .carousel(itemWidth: 260)
    case 1: .grid(columns: 2, spacing: 8)
    default: .rows()
    }
}
```

よく使う形として `.rows()`、`.grid(columns:spacing:)`、`.carousel(itemWidth:)` を用意しています。ほかの形は `NSCollectionLayoutSection` を自分で作り、セルの高さを `.estimated` にしてください。計算済みの高さがセルから伝わります。ヘッダー、フッター、装飾ビュー、`delegate` も通常どおり使えます。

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

プロフィールや検索欄のように数の少ない要素は、SwiftUI で作れます。座標の計算は要りません。

```swift
enum Header: Identifiable {
    case banner, tabs

    var id: Self { self }
}

// ビューコントローラの中で
dataSource.register(Header.self, in: self) { header in
    switch header {
    case .banner: BannerView()
    case .tabs: TabsView()
    }
}
```

- 画面の外にあるあいだも、入力中の文字などの状態が保たれます。
- データはそのままでビューだけを更新したいときは、`updateSwiftUIViews()` を呼びます。SwiftUI のアプリでは、`context` の環境値とトランザクションを渡してください。
- すべての行を SwiftUI で作る場合は、`UIHostingConfiguration` を使うセルを登録します。動作しますが、計測はメインスレッドで行われます。

### 上端に固定する行

`HitchlessListCollectionView` は、縦 1 列専用のリストです。行を一覧の上端に固定したいときに、`UICollectionView` の代わりに使います。UIKit のセルも SwiftUI のビューも固定できます。

```swift
let list = HitchlessListCollectionView()
list.stickyStyle = .stacked
list.stickyProvider = { item in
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

`HitchlessListCollectionView` は、見えている行の位置も保ちます。

- **上に行が増えたとき**: 画面に見えている行の位置を保ちます。
- **途中から開くとき**: 会話の途中などから開く場合は、`initialItem` を設定すると、その行が上端に来た状態で開きます。あとから上に行が増えても位置を保ちます。
- **ヘッダーの下を差し替えるとき**: スナップショットを適用する直前に `pinItem(where:)` を呼ぶと、タブの行などを画面上の同じ高さに留められます。ユーザーがスクロールすると解除されます。
- **特定の行へ移動するとき**: `scrollToItem(at:at:animated:)` を使います。固定した行に隠れないようにするには、`layoutAttributesForItem(at:)` の位置から `stickyHeight` を引いた位置へ移動してください。

## 制約

- **レイアウトは手で書く**: 右から左へ書く言語への対応も含めて、部品ごとの `CGRect` を自分で計算します。セルが単純な場合や少ない場合は、`List` や標準の `UICollectionView` のほうが簡潔です。
- **高さはセルに任せる**: セルの高さは `.estimated` にしてください。`.absolute` や `.fractionalHeight` にすると、計算した高さは使われません。
- **遠くのセルの高さは見積もり**: 自分で高さを決める通常のセルと同じく、新しいセルが現れるときにスクロールバーが少し動くことがあります。
- **縦 1 列専用のリストにない機能**: `HitchlessListCollectionView` は、ヘッダー、フッター、スワイプ操作、ドラッグでの並べ替えに対応していません。必要な場合は Apple 標準のレイアウトを使ってください。
- **SwiftUI のビューはメインスレッドで計測する**: 繰り返し並ぶセルには使わず、少数のセルにとどめてください。
- **とても長い一覧**: スナップショットの作成と比較はメインスレッドで行うため、件数が増えるほど時間がかかります。数千件を超えるときは、スクロールに合わせて少しずつ追加してください。
- **セクション単位のスナップショット**: `apply(_:to:)` では内容の変化を検出しません。`reconfigureItems` を使ってください。
- **iOS 18 の `NavigationLink`**: `UINavigationController` の中では、SwiftUI のセルに置いた `NavigationLink` が押せません。`Button` にして、ビューコントローラから遷移してください。SwiftUI の `NavigationStack` の中や iOS 26 以上では問題ありません。

## ライセンス

[MIT License](LICENSE) で公開しています。
