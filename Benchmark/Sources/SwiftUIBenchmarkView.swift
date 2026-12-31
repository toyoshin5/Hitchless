import SwiftUI
import UIKit

struct SwiftUIBenchmarkView: View {
    let items: [BenchmarkItem]
    let config: BenchmarkConfig
    @State private var driver: ScrollDriver

    init(items: [BenchmarkItem], config: BenchmarkConfig) {
        self.items = items
        self.config = config
        _driver = State(initialValue: ScrollDriver(config: config))
    }

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    SwiftUIBenchmarkRow(item: item)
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

private struct SwiftUIBenchmarkRow: View {
    let item: BenchmarkItem

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: BenchmarkStyle.avatarSpacing) {
                ZStack {
                    Circle()
                        .fill(BenchmarkStyle.avatarSwiftUIColor(index: item.avatarColorIndex))
                        .frame(width: BenchmarkStyle.avatarSize, height: BenchmarkStyle.avatarSize)
                    Text(item.avatarInitials)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        Text(item.authorName)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color(uiColor: .label))
                            .lineLimit(1)
                        Text(item.handle)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(Color(uiColor: .secondaryLabel))
                            .lineLimit(1)
                        Text(item.categoryBadge)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(uiColor: .systemBlue))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color(uiColor: .systemBlue).opacity(0.12))
                            )
                            .fixedSize()
                        Spacer(minLength: 4)
                        Text(item.timeText)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(Color(uiColor: .tertiaryLabel))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .frame(height: BenchmarkStyle.headerHeight)

                    Text(item.bodyText)
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(Color(uiColor: .label))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)

                    HStack(spacing: BenchmarkStyle.tagSpacing) {
                        ForEach(item.tags, id: \.self) { tag in
                            Text(tag)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color(uiColor: .secondaryLabel))
                                .padding(.horizontal, BenchmarkStyle.tagHorizontalInset)
                                .frame(height: BenchmarkStyle.tagHeight)
                                .background(
                                    Capsule()
                                        .fill(Color(uiColor: .tertiarySystemFill))
                                )
                                .fixedSize()
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 8)

                    if let quoteAuthor = item.quoteAuthor, let quoteBody = item.quoteBody {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(quoteAuthor)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color(uiColor: .label))
                                .lineLimit(1)
                            Text(quoteBody)
                                .font(.system(size: 13, weight: .regular))
                                .foregroundStyle(Color(uiColor: .secondaryLabel))
                                .lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(BenchmarkStyle.quotePadding)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(uiColor: .secondarySystemBackground))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color(uiColor: .separator), lineWidth: 0.5)
                        )
                        .padding(.top, 8)
                    }

                    HStack(spacing: 0) {
                        metric(systemName: "bubble.left", count: item.replyCount)
                        Spacer()
                        metric(systemName: "arrow.2.squarepath", count: item.repostCount)
                        Spacer()
                        metric(systemName: "heart", count: item.likeCount)
                        Spacer()
                        metric(systemName: "chart.bar", count: item.viewCount)
                    }
                    .frame(height: BenchmarkStyle.footerHeight)
                    .padding(.top, 10)
                }
            }
            .padding(.horizontal, BenchmarkStyle.horizontalPadding)
            .padding(.vertical, BenchmarkStyle.verticalPadding)

            if !item.replies.isEmpty {
                VStack(spacing: BenchmarkStyle.replySpacing) {
                    ForEach(item.replies.indices, id: \.self) { index in
                        reply(item.replies[index])
                    }
                }
                .padding(.horizontal, BenchmarkStyle.horizontalPadding)
                .padding(.bottom, BenchmarkStyle.verticalPadding)
            }

            Rectangle()
                .fill(Color(uiColor: .separator))
                .frame(height: BenchmarkStyle.separatorHeight)
        }
    }

    private func reply(_ reply: BenchmarkReply) -> some View {
        HStack(alignment: .top, spacing: BenchmarkStyle.replyPadding) {
            Text(reply.initials)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: BenchmarkStyle.replyAvatarSize, height: BenchmarkStyle.replyAvatarSize)
                .background(
                    Circle()
                        .fill(Color(uiColor: BenchmarkStyle.avatarColors[reply.avatarColorIndex]))
                )

            VStack(alignment: .leading, spacing: BenchmarkStyle.replyLineSpacing) {
                HStack(spacing: BenchmarkStyle.replyLineSpacing) {
                    Text(reply.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(uiColor: .label))
                    Text(reply.handle)
                        .foregroundStyle(Color(uiColor: .secondaryLabel))
                    Spacer(minLength: BenchmarkStyle.replyLineSpacing)
                    Text(reply.timeText)
                        .foregroundStyle(Color(uiColor: .secondaryLabel))
                }
                .font(.system(size: 12))
                .lineLimit(1)

                Text(reply.body)
                    .font(.system(size: 13))
                    .foregroundStyle(Color(uiColor: .label))
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: BenchmarkStyle.replyMetricSpacing) {
                    replyMetric(systemName: "bubble.left", text: reply.commentText)
                    replyMetric(systemName: "heart", text: reply.likeText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(BenchmarkStyle.replyPadding)
        .background(
            RoundedRectangle(cornerRadius: BenchmarkStyle.replyCornerRadius)
                .fill(Color(uiColor: .secondarySystemBackground))
        )
    }

    private func replyMetric(systemName: String, text: String) -> some View {
        HStack(spacing: BenchmarkStyle.replyLineSpacing) {
            Image(systemName: systemName)
                .resizable()
                .scaledToFit()
                .frame(width: BenchmarkStyle.replyIconSize, height: BenchmarkStyle.replyIconSize)
            Text(text)
                .font(.system(size: 12, weight: .regular).monospacedDigit())
        }
        .foregroundStyle(Color(uiColor: .secondaryLabel))
        .frame(height: BenchmarkStyle.replyMetricHeight)
    }

    private func metric(systemName: String, count: Int) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemName)
                .font(.system(size: 12))
            Text(BenchmarkStyle.formatCount(count))
                .font(.system(size: 12, weight: .regular).monospacedDigit())
        }
        .foregroundStyle(Color(uiColor: .secondaryLabel))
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
