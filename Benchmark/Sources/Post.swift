import UIKit

/// A post of a mixed timeline. What is attached below the text differs from post to post.
struct Post: Identifiable, Equatable, Sendable {
    enum Kind: Int, CaseIterable, Sendable {
        case poll
        case standings
        case review
        case weather
    }

    enum Attachment: Equatable, Sendable {
        case poll([PollOption])
        case standings([Team])
        case review([Rating])
        case weather([Day])
    }

    struct PollOption: Equatable, Sendable {
        let title: String
        let percent: Int
        let isChosen: Bool
        let voterColors: [UIColor]
    }

    struct Team: Equatable, Sendable {
        let rank: Int
        let name: String
        let color: UIColor
        /// Wins, draws, losses and points
        let numbers: [Int]
    }

    struct Rating: Equatable, Sendable {
        static let starCount = 5

        let title: String
        let stars: Int
        let score: String
    }

    struct Day: Equatable, Sendable {
        let name: String
        let symbolName: String
        let rainPercent: Int
        let low: Int
        let high: Int
        /// The length of the temperature bar, from 0 to 1
        let level: CGFloat
    }

    struct Reaction: Equatable, Sendable {
        let emoji: String
        let count: Int
    }

    struct Metric: Equatable, Sendable {
        let symbolName: String
        let text: String
    }

    let id: Int
    let kind: Kind
    let authorName: String
    let handle: String
    let timeText: String
    let avatarColor: UIColor
    let text: String
    let attachment: Attachment
    /// Two lines of five
    let reactions: [[Reaction]]
    let metrics: [Metric]
}

enum PostStyle {
    static let padding = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
    static let avatarSize: CGFloat = 40
    static let separatorHeight: CGFloat = 0.5
}

// MARK: Sample data

extension Post {
    /// The same posts on every launch
    static func timeline(count: Int) -> [Post] {
        (0..<count).map(Post.init(id:))
    }

    private init(id: Int) {
        let author = Self.authors[Self.pick(id, 1, Self.authors.count)]
        let kind = Kind.allCases[Self.pick(id, 991, Kind.allCases.count)]
        self.id = id
        self.kind = kind
        authorName = author.name
        handle = author.handle
        timeText = "\(1 + Self.pick(id, 2, 59))分前"
        avatarColor = Self.color(id)
        text = Self.text(id, kind)
        attachment = Self.attachment(id, kind)
        reactions = (0..<2).map { line in
            (0..<5).map { index in
                let number = line * 5 + index
                return Reaction(emoji: Self.emoji[(number + id) % Self.emoji.count], count: 1 + Self.pick(id, number, 300))
            }
        }
        metrics = [
            Metric(symbolName: "bubble.left", text: Self.countText(Self.pick(id, 3, 120))),
            Metric(symbolName: "arrow.2.squarepath", text: Self.countText(Self.pick(id, 4, 450))),
            Metric(symbolName: "heart", text: Self.countText(10 + Self.pick(id, 5, 3200))),
            Metric(symbolName: "chart.bar", text: Self.countText(200 + Self.pick(id, 6, 45000)))
        ]
    }

    private static let authors: [(name: String, handle: String)] = [
        ("山田 太郎", "@yamada_dev"), ("佐藤 花子", "@sato_ui"), ("鈴木 健一", "@suzuki_ios"), ("高橋 美咲", "@takahashi_m"),
        ("田中 悠真", "@tanaka_perf"), ("伊藤 凛", "@ito_swift"), ("渡辺 翔太", "@watanabe_s"), ("中村 彩", "@nakamura_a")
    ]
    private static let emoji = ["👍", "😂", "🎉", "😍", "🔥", "👏", "😮", "🙏", "💯", "✨", "🥹", "👀"]
    private static let colors = [
        UIColor(red: 0.24, green: 0.52, blue: 0.92, alpha: 1), UIColor(red: 0.16, green: 0.65, blue: 0.48, alpha: 1),
        UIColor(red: 0.85, green: 0.44, blue: 0.20, alpha: 1), UIColor(red: 0.56, green: 0.36, blue: 0.84, alpha: 1),
        UIColor(red: 0.82, green: 0.28, blue: 0.44, alpha: 1), UIColor(red: 0.20, green: 0.58, blue: 0.68, alpha: 1)
    ]

    private static func color(_ index: Int) -> UIColor {
        colors[index % colors.count]
    }

    private static func countText(_ count: Int) -> String {
        count >= 1000 ? String(format: "%.1fk", Double(count) / 1000) : "\(count)"
    }

    /// A number from 0 to `count` - 1 that looks random but is the same for the same post and salt
    private static func pick(_ id: Int, _ salt: Int, _ count: Int) -> Int {
        var value = (UInt64(id) &* 1_000_003 &+ UInt64(salt) &+ 1) &* 0x9E37_79B9_7F4A_7C15
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return Int((value ^ (value >> 31)) % UInt64(count))
    }

    private static func text(_ id: Int, _ kind: Kind) -> String {
        switch kind {
        case .poll:
            [
                "今度の連休、どこに行きたいですか？", "次の集まりの場所を決めたいです。投票してください！",
                "みんなの意見が聞きたい。", "来月の旅行、行き先で迷っています。おすすめも教えてください"
            ][pick(id, 77, 4)]
        case .standings: "昨日までの順位です。今年は最後まで分かりませんね。"
        case .review: "駅前にできたお店に行ってきました。料理は文句なし、また行きます。"
        case .weather: "今週の天気です。週の後半は荷物に傘を入れておくとよさそうです。"
        }
    }

    private static func attachment(_ id: Int, _ kind: Kind) -> Attachment {
        switch kind {
        case .poll:
            let votes = (0..<5).map { 5 + pick(id, $0, 60) }
            let shares = votes.map { $0 * 100 / votes.reduce(0, +) }
            let missing = 100 - shares.reduce(0, +)
            return .poll(shares.enumerated().map { index, share in
                let percent = share + (index < missing ? 1 : 0)
                return PollOption(
                    title: ["海がいい", "山でのんびり", "近場の温泉", "家でゆっくりしたい", "まだ決められない"][(index + id) % 5],
                    percent: percent,
                    isChosen: index == pick(id, 9, 5),
                    voterColors: (0..<min(5, 1 + percent / 10)).map { color($0 + id) }
                )
            })
        case .standings:
            return .standings((0..<6).map { index in
                let wins = 24 - index * 2 - pick(id, index, 2)
                let draws = pick(id, index + 6, 3)
                return Team(
                    rank: index + 1,
                    name: ["東京", "横浜", "大阪", "神戸", "広島", "札幌"][(index + id) % 6],
                    color: color(index + id),
                    numbers: [wins, draws, 34 - wins - draws, wins * 3 + draws]
                )
            })
        case .review:
            return .review(["味", "雰囲気", "接客", "コスパ", "アクセス", "総合"].enumerated().map { index, title in
                let score = 28 + pick(id, index, 23)
                return Rating(title: title, stars: (score + 5) / 10, score: "\(score / 10).\(score % 10)")
            })
        case .weather:
            return .weather(["月", "火", "水", "木", "金", "土", "日"].enumerated().map { index, name in
                let low = pick(id, index, 10)
                let high = low + 4 + pick(id, index + 7, 9)
                return Day(
                    name: name,
                    symbolName: ["sun.max.fill", "cloud.fill", "cloud.rain.fill", "cloud.sun.fill"][pick(id, index + 3, 4)],
                    rainPercent: pick(id, index + 5, 10) * 10,
                    low: low,
                    high: high,
                    level: CGFloat(high) / 24
                )
            })
        }
    }
}
