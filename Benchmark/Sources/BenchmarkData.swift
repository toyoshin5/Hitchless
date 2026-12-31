import SwiftUI
import UIKit

struct BenchmarkReply: Equatable, Sendable {
    let name: String
    let handle: String
    let initials: String
    let avatarColorIndex: Int
    let timeText: String
    let body: String
    let commentText: String
    let likeText: String
}

struct BenchmarkItem: Identifiable, Equatable, Sendable {
    let id: Int
    let authorName: String
    let handle: String
    let timeText: String
    let categoryBadge: String
    let avatarInitials: String
    let avatarColorIndex: Int
    let bodyText: String
    let tags: [String]
    let quoteAuthor: String?
    let quoteBody: String?
    let replyCount: Int
    let repostCount: Int
    let likeCount: Int
    let viewCount: Int
    let replies: [BenchmarkReply]
}

enum BenchmarkStyle {
    static let horizontalPadding: CGFloat = 16
    static let verticalPadding: CGFloat = 12
    static let avatarSize: CGFloat = 40
    static let avatarSpacing: CGFloat = 12
    static let headerHeight: CGFloat = 20
    static let tagHeight: CGFloat = 22
    static let tagSpacing: CGFloat = 6
    static let tagHorizontalInset: CGFloat = 8
    static let quotePadding: CGFloat = 10
    static let footerHeight: CGFloat = 20
    static let replySpacing: CGFloat = 6
    static let replyPadding: CGFloat = 8
    static let replyCornerRadius: CGFloat = 10
    static let replyAvatarSize: CGFloat = 24
    static let replyLineSpacing: CGFloat = 4
    static let replyMetricHeight: CGFloat = 16
    static let replyMetricSpacing: CGFloat = 16
    static let replyIconSize: CGFloat = 14
    static let separatorHeight: CGFloat = 0.5

    static let authorFont = UIFont.systemFont(ofSize: 15, weight: .semibold)
    static let handleFont = UIFont.systemFont(ofSize: 13, weight: .regular)
    static let timeFont = UIFont.systemFont(ofSize: 12, weight: .regular)
    static let badgeFont = UIFont.systemFont(ofSize: 11, weight: .medium)
    static let avatarFont = UIFont.systemFont(ofSize: 14, weight: .bold)
    static let bodyFont = UIFont.systemFont(ofSize: 15, weight: .regular)
    static let tagFont = UIFont.systemFont(ofSize: 12, weight: .medium)
    static let quoteAuthorFont = UIFont.systemFont(ofSize: 13, weight: .semibold)
    static let quoteBodyFont = UIFont.systemFont(ofSize: 13, weight: .regular)
    static let footerFont = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    static let replyAvatarFont = UIFont.systemFont(ofSize: 10, weight: .bold)
    static let replyNameFont = UIFont.systemFont(ofSize: 13, weight: .semibold)
    static let replyDetailFont = UIFont.systemFont(ofSize: 12, weight: .regular)
    static let replyBodyFont = UIFont.systemFont(ofSize: 13, weight: .regular)

    static let avatarColors: [UIColor] = [
        UIColor(red: 0.24, green: 0.52, blue: 0.92, alpha: 1.0),
        UIColor(red: 0.16, green: 0.65, blue: 0.48, alpha: 1.0),
        UIColor(red: 0.85, green: 0.44, blue: 0.20, alpha: 1.0),
        UIColor(red: 0.56, green: 0.36, blue: 0.84, alpha: 1.0),
        UIColor(red: 0.82, green: 0.28, blue: 0.44, alpha: 1.0),
        UIColor(red: 0.20, green: 0.58, blue: 0.68, alpha: 1.0)
    ]

    static func avatarUIColor(index: Int) -> UIColor {
        avatarColors[abs(index) % avatarColors.count]
    }

    static func avatarSwiftUIColor(index: Int) -> Color {
        Color(uiColor: avatarUIColor(index: index))
    }

    static func formatCount(_ count: Int) -> String {
        if count >= 1000 {
            return String(format: "%.1fk", Double(count) / 1000.0)
        }
        return "\(count)"
    }
}

private struct SplitMix64 {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    mutating func nextInt(upperBound: Int) -> Int {
        Int(next() % UInt64(upperBound))
    }
}

enum BenchmarkDataGenerator {
    private static let authors: [(String, String, String)] = [
        ("山田 太郎", "@yamada_dev", "YT"),
        ("佐藤 花子", "@sato_ui", "SH"),
        ("鈴木 健一", "@suzuki_ios", "SK"),
        ("高橋 美咲", "@takahashi_m", "TM"),
        ("田中 悠真", "@tanaka_perf", "TY"),
        ("伊藤 凛", "@ito_swift", "IR"),
        ("渡辺 翔太", "@watanabe_s", "WS"),
        ("中村 彩", "@nakamura_a", "NA")
    ]

    private static let categories = ["設計", "計測", "実装", "UI", "メモ", "改善"]

    private static let tagPool = [
        "#iOS", "#UIKit", "#SwiftUI", "#Hitchless",
        "#120Hz", "#Layout", "#Performance", "#CoreAnimation",
        "#Bench", "#Scroll"
    ]

    private static let sentences = [
        "120Hz表示では1フレーム8.33ms以内にレイアウトと描画を終える必要があります。",
        "スクロール中に文字の折り返しや制約解決が重なると、体感できるヒッチが発生します。",
        "裏スレッドで事前にCGRectと行高さを算出しておけば、再利用時の負荷を大幅に削れます。",
        "CompositionalLayoutは書きやすい反面、高速スクロール時に自己サイズ計測が連続します。",
        "LazyVStackは宣言的で簡潔ですが、要素が増えるほど新規出現時のbody評価が積み上がります。",
        "日本語とEnglishが混在すると行折り返し計算が増え、可変長セルの性能差がはっきり出ます。",
        "実機iPhoneのReleaseビルドとAnimation Hitchesで、体感に近い滑らかさを客観比較できます。",
        "タグや引用カードのように条件分岐で高さが変わる部品があると、レイアウト負荷の差が広がります。"
    ]

    private static let quoteBodies = [
        "AppleのガイドラインではAnimation Hitch Rate 5ms/s未満が良好の目安とされています。",
        "高速スクロールでは次々に新しい行が画面へ入るため、事前レイアウト計算の差が体感に直結します。",
        "見た目を完全に揃えた同一データで計測することで、フレームワークごとの純粋な性能差を確認できます。"
    ]

    static func generate(count: Int, replyCount: Int) -> [BenchmarkItem] {
        var rng = SplitMix64(state: 0x20261229_120F5EED)
        var result: [BenchmarkItem] = []
        result.reserveCapacity(count)

        for i in 0..<count {
            let author = authors[rng.nextInt(upperBound: authors.count)]
            let category = categories[rng.nextInt(upperBound: categories.count)]
            let minutes = 1 + rng.nextInt(upperBound: 59)
            let timeText = i < 60 ? "\(minutes)分前" : "\(1 + (i % 23))時間前"

            let sentenceCount = 1 + rng.nextInt(upperBound: 2)
            var parts: [String] = []
            parts.reserveCapacity(sentenceCount)
            for s in 0..<sentenceCount {
                let idx = (i + s + rng.nextInt(upperBound: sentences.count)) % sentences.count
                parts.append(sentences[idx])
            }
            let bodyText = "[\(i + 1)] " + parts.joined(separator: " ")

            let tagCount = 1 + rng.nextInt(upperBound: 3)
            var tags: [String] = []
            var startIdx = rng.nextInt(upperBound: tagPool.count)
            for _ in 0..<tagCount {
                tags.append(tagPool[startIdx % tagPool.count])
                startIdx += 1 + rng.nextInt(upperBound: 2)
            }

            let hasQuote = rng.nextInt(upperBound: 10) < 4
            let quoteAuthor: String?
            let quoteBody: String?
            if hasQuote {
                let qa = authors[rng.nextInt(upperBound: authors.count)]
                quoteAuthor = "\(qa.0) \(qa.1)"
                quoteBody = quoteBodies[rng.nextInt(upperBound: quoteBodies.count)]
            } else {
                quoteAuthor = nil
                quoteBody = nil
            }

            result.append(
                BenchmarkItem(
                    id: i,
                    authorName: author.0,
                    handle: author.1,
                    timeText: timeText,
                    categoryBadge: category,
                    avatarInitials: author.2,
                    avatarColorIndex: i % BenchmarkStyle.avatarColors.count,
                    bodyText: bodyText,
                    tags: tags,
                    quoteAuthor: quoteAuthor,
                    quoteBody: quoteBody,
                    replyCount: rng.nextInt(upperBound: 120),
                    repostCount: rng.nextInt(upperBound: 450),
                    likeCount: 10 + rng.nextInt(upperBound: 3200),
                    viewCount: 200 + rng.nextInt(upperBound: 45000),
                    replies: (0..<replyCount).map { reply(itemIndex: i, index: $0) }
                )
            )
        }
        return result
    }

    private static func reply(itemIndex: Int, index: Int) -> BenchmarkReply {
        var rng = SplitMix64(state: UInt64(itemIndex * 31 + index) &* 0x9E3779B97F4A7C15 &+ 1)
        let author = authors[rng.nextInt(upperBound: authors.count)]
        let firstSentence = rng.nextInt(upperBound: sentences.count)
        let sentenceCount = 1 + rng.nextInt(upperBound: 3)
        return BenchmarkReply(
            name: author.0,
            handle: author.1,
            initials: author.2,
            avatarColorIndex: rng.nextInt(upperBound: BenchmarkStyle.avatarColors.count),
            timeText: "\(1 + rng.nextInt(upperBound: 58))分",
            body: (0..<sentenceCount).map { sentences[(firstSentence + $0) % sentences.count] }.joined(),
            commentText: "\(rng.nextInt(upperBound: 120))",
            likeText: "\(rng.nextInt(upperBound: 980))"
        )
    }
}
