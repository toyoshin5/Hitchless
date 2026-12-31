import SwiftUI
import UIKit

struct SwiftUIBenchmarkView: View {
    let posts: [Post]
    let driver: ScrollDriver

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(posts) { post in
                    PostRow(post: post)
                }
            }
            .background(
                ScrollViewFinder { scrollView in
                    driver.attach(to: scrollView)
                }
            )
        }
    }
}

private struct PostRow: View {
    let post: Post

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Circle()
                    .fill(Color(uiColor: post.avatarColor))
                    .frame(width: PostStyle.avatarSize, height: PostStyle.avatarSize)

                VStack(alignment: .leading, spacing: 8) {
                    header
                    Text(post.text)
                        .font(.system(size: 15))
                        .fixedSize(horizontal: false, vertical: true)
                    AttachmentView(attachment: post.attachment)
                    reactions
                    metrics
                }
            }
            .padding(EdgeInsets(PostStyle.padding))

            Rectangle()
                .fill(Color(uiColor: .separator))
                .frame(height: PostStyle.separatorHeight)
        }
        .foregroundStyle(Color(uiColor: .label))
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(post.authorName)
                .font(.system(size: 15, weight: .semibold))
            Text(post.handle)
                .font(.system(size: 13))
                .foregroundStyle(Color(uiColor: .secondaryLabel))
            Spacer(minLength: 0)
            Text(post.timeText)
                .font(.system(size: 12))
                .foregroundStyle(Color(uiColor: .tertiaryLabel))
        }
        .lineLimit(1)
    }

    private var reactions: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(post.reactions.indices, id: \.self) { line in
                HStack(spacing: 6) {
                    ForEach(post.reactions[line], id: \.emoji) { reaction in
                        HStack(spacing: 4) {
                            Text(reaction.emoji)
                                .font(.system(size: 13))
                            Text("\(reaction.count)")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .fixedSize()
                        .padding(5)
                        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 12))
                    }
                }
            }
        }
    }

    private var metrics: some View {
        HStack(spacing: 8) {
            ForEach(post.metrics, id: \.symbolName) { metric in
                HStack(spacing: 4) {
                    Symbol(name: metric.symbolName, size: 14)
                    Text(metric.text)
                        .font(.system(size: 12))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(Color(uiColor: .secondaryLabel))
    }
}

private struct AttachmentView: View {
    let attachment: Post.Attachment

    var body: some View {
        switch attachment {
        case let .poll(options):
            VStack(spacing: 5) {
                ForEach(options, id: \.title, content: pollOption)
            }
        case let .standings(teams):
            card { ForEach(teams, id: \.rank, content: team) }
        case let .review(ratings):
            card { ForEach(ratings, id: \.title, content: rating) }
        case let .weather(days):
            card { ForEach(days, id: \.name, content: day) }
        }
    }

    private func card(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 8, content: content)
            .padding(10)
            .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 10))
    }

    private func pollOption(_ option: Post.PollOption) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                Symbol(name: option.isChosen ? "checkmark.circle.fill" : "circle", size: 16)
                    .foregroundStyle(Color(uiColor: .systemBlue))
                Text(option.title)
                    .font(.system(size: 13, weight: .medium))
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    ForEach(option.voterColors.indices, id: \.self) { index in
                        Circle()
                            .fill(Color(uiColor: option.voterColors[index]))
                            .frame(width: 16, height: 16)
                    }
                }
                Text("\(option.percent)%")
                    .font(.system(size: 13, weight: .semibold))
            }
            LevelBar(level: CGFloat(option.percent) / 100, color: Color(uiColor: .systemBlue))
        }
        .padding(7)
        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 8))
    }

    private func team(_ team: Post.Team) -> some View {
        HStack(spacing: 10) {
            Text("\(team.rank)")
                .fontWeight(.semibold)
            Circle()
                .fill(Color(uiColor: team.color))
                .frame(width: 16, height: 16)
            Text(team.name)
            Spacer(minLength: 0)
            ForEach(team.numbers.indices, id: \.self) { index in
                Text("\(team.numbers[index])")
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
            }
        }
        .font(.system(size: 12))
    }

    private func rating(_ rating: Post.Rating) -> some View {
        HStack(spacing: 4) {
            Text(rating.title)
                .foregroundStyle(Color(uiColor: .secondaryLabel))
            Spacer(minLength: 0)
            ForEach(0..<Post.Rating.starCount, id: \.self) { index in
                Symbol(name: index < rating.stars ? "star.fill" : "star", size: 14)
                    .foregroundStyle(Color(uiColor: .systemYellow))
            }
            Text(rating.score)
                .fontWeight(.semibold)
        }
        .font(.system(size: 12))
    }

    private func day(_ day: Post.Day) -> some View {
        HStack(spacing: 8) {
            Text(day.name)
                .fontWeight(.medium)
            Symbol(name: day.symbolName, size: 16)
                .foregroundStyle(Color(uiColor: .systemOrange))
            Text("\(day.rainPercent)%")
                .font(.system(size: 11))
                .foregroundStyle(Color(uiColor: .systemBlue))
            Text("\(day.low)°")
                .foregroundStyle(Color(uiColor: .secondaryLabel))
            LevelBar(level: day.level, color: Color(uiColor: .systemOrange))
            Text("\(day.high)°")
        }
        .font(.system(size: 13))
    }
}

private struct Symbol: View {
    let name: String
    let size: CGFloat

    var body: some View {
        Image(systemName: name)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
    }
}

private struct LevelBar: View {
    private struct Fill: Shape {
        let level: CGFloat

        func path(in rect: CGRect) -> Path {
            Capsule().path(in: CGRect(x: rect.minX, y: rect.minY, width: rect.width * level, height: rect.height))
        }
    }

    let level: CGFloat
    let color: Color

    var body: some View {
        Capsule()
            .fill(Color(uiColor: .tertiarySystemFill))
            .overlay(Fill(level: level).fill(color))
            .frame(height: PostContent.barHeight)
    }
}

private extension EdgeInsets {
    init(_ insets: UIEdgeInsets) {
        self.init(top: insets.top, leading: insets.left, bottom: insets.bottom, trailing: insets.right)
    }
}

private struct ScrollViewFinder: UIViewRepresentable {
    let onFound: @MainActor (UIScrollView) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.onFound = onFound
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.onFound = onFound
        uiView.locate()
    }

    final class ProbeView: UIView {
        var onFound: (@MainActor (UIScrollView) -> Void)?
        private var didFind = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            locate()
        }

        func locate() {
            guard !didFind else { return }
            var current: UIView? = superview
            while let view = current {
                if let scrollView = view as? UIScrollView {
                    didFind = true
                    onFound?(scrollView)
                    return
                }
                current = view.superview
            }
        }
    }
}
