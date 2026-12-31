import UIKit

/// The contents of a post as a tree of rows, columns and cards. The UIKit approaches share it, so that they show exactly the
/// same views and differ only in who lays them out: Auto Layout or frames that were calculated in advance.
indirect enum PostContent: Sendable {
    /// `lines` is 1 for a single line, or 0 for as many as the text needs
    case text(String, UIFont, UIColor = .label, lines: Int = 1)
    case symbol(String, size: CGFloat, UIColor)
    case circle(size: CGFloat, UIColor)
    /// A bar that is filled from the left, from 0 to 1
    case bar(CGFloat, UIColor)
    case spacer
    case row([PostContent], spacing: CGFloat, alignsTop: Bool = false, isEqual: Bool = false)
    case column([PostContent], spacing: CGFloat)
    case card(PostContent, padding: CGFloat, cornerRadius: CGFloat)

    static let barHeight: CGFloat = 4
}

extension PostContent {
    init(_ post: Post) {
        let header = Self.row([
            .text(post.authorName, .systemFont(ofSize: 15, weight: .semibold)),
            .text(post.handle, .systemFont(ofSize: 13), .secondaryLabel),
            .spacer,
            .text(post.timeText, .systemFont(ofSize: 12), .tertiaryLabel)
        ], spacing: 6)
        let reactions = Self.column(post.reactions.map { line in
            .row(line.map { reaction in
                .card(.row([
                    .text(reaction.emoji, .systemFont(ofSize: 13)),
                    .text("\(reaction.count)", .systemFont(ofSize: 12, weight: .medium))
                ], spacing: 4), padding: 5, cornerRadius: 12)
            } + [.spacer], spacing: 6)
        }, spacing: 6)
        let metrics = Self.row(post.metrics.map { metric in
            .row([
                .symbol(metric.symbolName, size: 14, .secondaryLabel),
                .text(metric.text, .systemFont(ofSize: 12), .secondaryLabel),
                .spacer
            ], spacing: 4)
        }, spacing: 8, isEqual: true)

        self = .row([
            .circle(size: PostStyle.avatarSize, post.avatarColor),
            .column([
                header, .text(post.text, .systemFont(ofSize: 15), lines: 0), Self.attachment(post.attachment), reactions, metrics
            ], spacing: 8)
        ], spacing: 12, alignsTop: true)
    }

    private static func attachment(_ attachment: Post.Attachment) -> PostContent {
        switch attachment {
        case let .poll(options): .column(options.map(pollOption), spacing: 5)
        case let .standings(teams): .card(.column(teams.map(team), spacing: 8), padding: 10, cornerRadius: 10)
        case let .review(ratings): .card(.column(ratings.map(rating), spacing: 8), padding: 10, cornerRadius: 10)
        case let .weather(days): .card(.column(days.map(day), spacing: 8), padding: 10, cornerRadius: 10)
        }
    }

    private static func pollOption(_ option: Post.PollOption) -> PostContent {
        .card(.column([
            .row([
                .symbol(option.isChosen ? "checkmark.circle.fill" : "circle", size: 16, .systemBlue),
                .text(option.title, .systemFont(ofSize: 13, weight: .medium)),
                .spacer,
                .row(option.voterColors.map { .circle(size: 16, $0) }, spacing: 2),
                .text("\(option.percent)%", .systemFont(ofSize: 13, weight: .semibold))
            ], spacing: 4),
            .bar(CGFloat(option.percent) / 100, .systemBlue)
        ], spacing: 5), padding: 7, cornerRadius: 8)
    }

    private static func team(_ team: Post.Team) -> PostContent {
        .row([
            .text("\(team.rank)", .systemFont(ofSize: 12, weight: .semibold)),
            .circle(size: 16, team.color),
            .text(team.name, .systemFont(ofSize: 12)),
            .spacer
        ] + team.numbers.map { .text("\($0)", .systemFont(ofSize: 12), .secondaryLabel) }, spacing: 10)
    }

    private static func rating(_ rating: Post.Rating) -> PostContent {
        .row([.text(rating.title, .systemFont(ofSize: 12), .secondaryLabel), .spacer]
            + (0..<Post.Rating.starCount).map { .symbol($0 < rating.stars ? "star.fill" : "star", size: 14, .systemYellow) }
            + [.text(rating.score, .systemFont(ofSize: 12, weight: .semibold))], spacing: 4)
    }

    private static func day(_ day: Post.Day) -> PostContent {
        .row([
            .text(day.name, .systemFont(ofSize: 13, weight: .medium)),
            .symbol(day.symbolName, size: 16, .systemOrange),
            .text("\(day.rainPercent)%", .systemFont(ofSize: 11), .systemBlue),
            .text("\(day.low)°", .systemFont(ofSize: 13), .secondaryLabel),
            .bar(day.level, .systemOrange),
            .text("\(day.high)°", .systemFont(ofSize: 13))
        ], spacing: 8)
    }
}

@MainActor
enum Symbols {
    private static var images: [String: UIImage] = [:]

    static func image(_ name: String) -> UIImage? {
        if let image = images[name] { return image }
        let image = UIImage(systemName: name)
        images[name] = image
        return image
    }
}
