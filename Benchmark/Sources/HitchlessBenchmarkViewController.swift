import Hitchless
import SwiftUI
import UIKit

struct HitchlessBenchmarkContainer: UIViewControllerRepresentable {
    let items: [BenchmarkItem]
    let config: BenchmarkConfig

    func makeUIViewController(context: Context) -> HitchlessBenchmarkViewController {
        HitchlessBenchmarkViewController(items: items, config: config)
    }

    func updateUIViewController(_ uiViewController: HitchlessBenchmarkViewController, context: Context) {}
}

struct HitchlessPostItem: HitchlessItem {
    struct Metrics: Equatable, Sendable {
        let width: CGFloat
    }

    struct ReplyFrames: Equatable, Sendable {
        let container: CGRect
        let avatar: CGRect
        let name: CGRect
        let handle: CGRect
        let time: CGRect
        let body: CGRect
        let commentIcon: CGRect
        let comment: CGRect
        let likeIcon: CGRect
        let like: CGRect
    }

    struct Frames: HitchlessItemFrames {
        let avatar: CGRect
        let author: CGRect
        let handle: CGRect
        let badge: CGRect
        let time: CGRect
        let body: CGRect
        let tags: [CGRect]
        let quoteContainer: CGRect?
        let quoteAuthor: CGRect
        let quoteBody: CGRect
        let footerMetrics: [CGRect]
        let replies: [ReplyFrames]
        let separator: CGRect
        let rowHeight: CGFloat
    }

    let item: BenchmarkItem
    var id: Int { item.id }

    func frames(with metrics: Metrics) -> Frames {
        let width = metrics.width
        let hPad = BenchmarkStyle.horizontalPadding
        let vPad = BenchmarkStyle.verticalPadding
        let avatarRect = CGRect(x: hPad, y: vPad, width: BenchmarkStyle.avatarSize, height: BenchmarkStyle.avatarSize)

        let contentX = avatarRect.maxX + BenchmarkStyle.avatarSpacing
        let contentWidth = max(40, width - contentX - hPad)

        let timeSize = Self.singleLineSize(item.timeText, font: BenchmarkStyle.timeFont)
        let timeRect = CGRect(
            x: contentX + contentWidth - timeSize.width,
            y: vPad + (BenchmarkStyle.headerHeight - timeSize.height) / 2,
            width: timeSize.width,
            height: timeSize.height
        )

        let badgeTextSize = Self.singleLineSize(item.categoryBadge, font: BenchmarkStyle.badgeFont)
        let badgeWidth = badgeTextSize.width + 12
        let badgeHeight = badgeTextSize.height + 4

        let authorSize = Self.singleLineSize(item.authorName, font: BenchmarkStyle.authorFont)
        let handleSize = Self.singleLineSize(item.handle, font: BenchmarkStyle.handleFont)

        let availableBeforeTime = max(20, timeRect.minX - contentX - 6)
        let authorWidth = min(authorSize.width, max(40, availableBeforeTime - badgeWidth - 12))
        let authorRect = CGRect(
            x: contentX,
            y: vPad + (BenchmarkStyle.headerHeight - authorSize.height) / 2,
            width: authorWidth,
            height: authorSize.height
        )

        let handleMaxWidth = max(0, availableBeforeTime - authorWidth - badgeWidth - 12)
        let handleWidth = min(handleSize.width, handleMaxWidth)
        let handleRect = CGRect(
            x: authorRect.maxX + 6,
            y: vPad + (BenchmarkStyle.headerHeight - handleSize.height) / 2,
            width: handleWidth,
            height: handleSize.height
        )

        let badgeRect = CGRect(
            x: (handleWidth > 0 ? handleRect.maxX : authorRect.maxX) + 6,
            y: vPad + (BenchmarkStyle.headerHeight - badgeHeight) / 2,
            width: badgeWidth,
            height: badgeHeight
        )

        let bodyY = vPad + BenchmarkStyle.headerHeight + 6
        let bodySize = Self.multilineSize(item.bodyText, font: BenchmarkStyle.bodyFont, width: contentWidth, maxLines: 0)
        let bodyRect = CGRect(x: contentX, y: bodyY, width: contentWidth, height: bodySize.height)

        let tagsY = bodyRect.maxY + 8
        var tagRects: [CGRect] = []
        var tagX = contentX
        for tag in item.tags {
            let textSize = Self.singleLineSize(tag, font: BenchmarkStyle.tagFont)
            let pillWidth = textSize.width + BenchmarkStyle.tagHorizontalInset * 2
            let rect = CGRect(x: tagX, y: tagsY, width: pillWidth, height: BenchmarkStyle.tagHeight)
            tagRects.append(rect)
            tagX = rect.maxX + BenchmarkStyle.tagSpacing
        }

        var cursorY = tagsY + BenchmarkStyle.tagHeight
        var quoteContainerRect: CGRect?
        var quoteAuthorRect = CGRect.zero
        var quoteBodyRect = CGRect.zero

        if let quoteAuthor = item.quoteAuthor, let quoteBody = item.quoteBody {
            let qPad = BenchmarkStyle.quotePadding
            let qInnerWidth = max(20, contentWidth - qPad * 2)
            let qaSize = Self.singleLineSize(quoteAuthor, font: BenchmarkStyle.quoteAuthorFont)
            let qbSize = Self.multilineSize(quoteBody, font: BenchmarkStyle.quoteBodyFont, width: qInnerWidth, maxLines: 3)

            quoteAuthorRect = CGRect(x: qPad, y: qPad, width: qInnerWidth, height: qaSize.height)
            quoteBodyRect = CGRect(x: qPad, y: quoteAuthorRect.maxY + 4, width: qInnerWidth, height: qbSize.height)

            let qHeight = quoteBodyRect.maxY + qPad
            let qRect = CGRect(x: contentX, y: cursorY + 8, width: contentWidth, height: qHeight)
            quoteContainerRect = qRect
            cursorY = qRect.maxY
        }

        let footerY = cursorY + 10
        let slotWidth = contentWidth / 4.0
        var footerRects: [CGRect] = []
        for idx in 0..<4 {
            footerRects.append(
                CGRect(
                    x: contentX + slotWidth * CGFloat(idx),
                    y: footerY,
                    width: slotWidth,
                    height: BenchmarkStyle.footerHeight
                )
            )
        }

        var contentMaxY = max(avatarRect.maxY, footerY + BenchmarkStyle.footerHeight) + vPad
        var replyFrames: [ReplyFrames] = []
        for reply in item.replies {
            let frames = Self.replyFrames(reply, origin: CGPoint(x: hPad, y: contentMaxY), width: width - hPad * 2)
            replyFrames.append(frames)
            contentMaxY = frames.container.maxY + BenchmarkStyle.replySpacing
        }
        if !replyFrames.isEmpty {
            contentMaxY += vPad - BenchmarkStyle.replySpacing
        }

        let rowHeight = contentMaxY + BenchmarkStyle.separatorHeight
        let separatorRect = CGRect(
            x: 0,
            y: rowHeight - BenchmarkStyle.separatorHeight,
            width: width,
            height: BenchmarkStyle.separatorHeight
        )

        return Frames(
            avatar: avatarRect,
            author: authorRect,
            handle: handleRect,
            badge: badgeRect,
            time: timeRect,
            body: bodyRect,
            tags: tagRects,
            quoteContainer: quoteContainerRect,
            quoteAuthor: quoteAuthorRect,
            quoteBody: quoteBodyRect,
            footerMetrics: footerRects,
            replies: replyFrames,
            separator: separatorRect,
            rowHeight: rowHeight
        )
    }

    private static func replyFrames(_ reply: BenchmarkReply, origin: CGPoint, width: CGFloat) -> ReplyFrames {
        let padding = BenchmarkStyle.replyPadding
        let spacing = BenchmarkStyle.replyLineSpacing
        let iconSize = CGSize(width: BenchmarkStyle.replyIconSize, height: BenchmarkStyle.replyIconSize)
        let avatar = CGRect(x: padding, y: padding, width: BenchmarkStyle.replyAvatarSize, height: BenchmarkStyle.replyAvatarSize)
        let left = avatar.maxX + padding
        let right = width - padding

        func centered(_ size: CGSize, x: CGFloat, top: CGFloat, height: CGFloat) -> CGRect {
            CGRect(x: x, y: top + (height - size.height) / 2, width: size.width, height: size.height)
        }

        let name = CGRect(origin: CGPoint(x: left, y: padding), size: singleLineSize(reply.name, font: BenchmarkStyle.replyNameFont))
        let handleSize = singleLineSize(reply.handle, font: BenchmarkStyle.replyDetailFont)
        let timeSize = singleLineSize(reply.timeText, font: BenchmarkStyle.replyDetailFont)
        let bodySize = multilineSize(reply.body, font: BenchmarkStyle.replyBodyFont, width: right - left, maxLines: 0)
        let body = CGRect(x: left, y: name.maxY + spacing, width: right - left, height: bodySize.height)

        let metricY = body.maxY + spacing
        let metricHeight = BenchmarkStyle.replyMetricHeight
        let commentIcon = centered(iconSize, x: left, top: metricY, height: metricHeight)
        let commentSize = singleLineSize(reply.commentText, font: BenchmarkStyle.footerFont)
        let comment = centered(commentSize, x: commentIcon.maxX + spacing, top: metricY, height: metricHeight)
        let likeIcon = centered(iconSize, x: comment.maxX + BenchmarkStyle.replyMetricSpacing, top: metricY, height: metricHeight)
        let likeSize = singleLineSize(reply.likeText, font: BenchmarkStyle.footerFont)

        return ReplyFrames(
            container: CGRect(origin: origin, size: CGSize(width: width, height: metricY + metricHeight + padding)),
            avatar: avatar,
            name: name,
            handle: centered(handleSize, x: name.maxX + spacing, top: name.minY, height: name.height),
            time: centered(timeSize, x: right - timeSize.width, top: name.minY, height: name.height),
            body: body,
            commentIcon: commentIcon,
            comment: comment,
            likeIcon: likeIcon,
            like: centered(likeSize, x: likeIcon.maxX + spacing, top: metricY, height: metricHeight)
        )
    }

    private static func singleLineSize(_ text: String, font: UIFont) -> CGSize {
        let size = (text as NSString).size(withAttributes: [.font: font])
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }

    private static func multilineSize(_ text: String, font: UIFont, width: CGFloat, maxLines: Int) -> CGSize {
        let rect = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font],
            context: nil
        )
        var height = ceil(rect.height)
        if maxLines > 0 {
            let maxHeight = ceil(font.lineHeight * CGFloat(maxLines))
            height = min(height, maxHeight)
        }
        return CGSize(width: width, height: height)
    }
}

final class HitchlessBenchmarkViewController: UIViewController, UICollectionViewDelegate {
    private let rows: [HitchlessRow<HitchlessPostItem>]
    private let driver: ScrollDriver
    private var currentWidth: CGFloat = 0

    private let cellRegistration = UICollectionView.CellRegistration<HitchlessPostCell, HitchlessPreparedItem<HitchlessPostItem>> { cell, _, prepared in
        cell.configure(prepared)
    }

    private lazy var listView = HitchlessCollectionView(in: self)

    private lazy var dataSource = HitchlessDataSource<HitchlessPostItem>(collectionView: listView) { [cellRegistration] list, indexPath, prepared in
        list.dequeueConfiguredReusableCell(using: cellRegistration, for: indexPath, item: prepared)
    }

    init(items: [BenchmarkItem], config: BenchmarkConfig) {
        rows = items.map { HitchlessRow(content: .item(HitchlessPostItem(item: $0))) }
        driver = ScrollDriver(config: config)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        listView.backgroundColor = .systemBackground
        listView.delegate = self
        listView.frame = view.bounds
        listView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(listView)
        driver.attach(to: listView)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = listView.rowWidth
        if width > 0, width != currentWidth {
            currentWidth = width
            dataSource.setRows(rows, metrics: .init(width: width), animated: false)
        }
    }
}

private final class HitchlessPostCell: UICollectionViewCell {
    private static let footerSymbols: [UIImage?] = {
        let iconNames = ["bubble.left", "arrow.2.squarepath", "heart", "chart.bar"]
        let symConfig = UIImage.SymbolConfiguration(pointSize: 12, weight: .regular)
        return iconNames.map { UIImage(systemName: $0, withConfiguration: symConfig) }
    }()

    private let avatarLabel = UILabel()
    private let authorLabel = UILabel()
    private let handleLabel = UILabel()
    private let badgeLabel = UILabel()
    private let timeLabel = UILabel()
    private let bodyLabel = UILabel()
    private var tagLabels: [UILabel] = []
    private let quoteContainer = UIView()
    private let quoteAuthorLabel = UILabel()
    private let quoteBodyLabel = UILabel()
    private var footerIconViews: [UIImageView] = []
    private var footerLabels: [UILabel] = []
    private var replyViews: [HitchlessReplyView] = []
    private let separatorView = UIView()

    private var frames: HitchlessPostItem.Frames?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    private func setupViews() {
        contentView.backgroundColor = .systemBackground

        avatarLabel.layer.cornerRadius = BenchmarkStyle.avatarSize / 2
        avatarLabel.layer.masksToBounds = true
        avatarLabel.font = BenchmarkStyle.avatarFont
        avatarLabel.textColor = .white
        avatarLabel.textAlignment = .center
        contentView.addSubview(avatarLabel)

        authorLabel.font = BenchmarkStyle.authorFont
        authorLabel.textColor = .label
        contentView.addSubview(authorLabel)

        handleLabel.font = BenchmarkStyle.handleFont
        handleLabel.textColor = .secondaryLabel
        contentView.addSubview(handleLabel)

        badgeLabel.font = BenchmarkStyle.badgeFont
        badgeLabel.textColor = .systemBlue
        badgeLabel.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.12)
        badgeLabel.textAlignment = .center
        badgeLabel.layer.cornerRadius = 6
        badgeLabel.layer.masksToBounds = true
        contentView.addSubview(badgeLabel)

        timeLabel.font = BenchmarkStyle.timeFont
        timeLabel.textColor = .tertiaryLabel
        contentView.addSubview(timeLabel)

        bodyLabel.font = BenchmarkStyle.bodyFont
        bodyLabel.textColor = .label
        bodyLabel.numberOfLines = 0
        contentView.addSubview(bodyLabel)

        for _ in 0..<3 {
            let label = UILabel()
            label.font = BenchmarkStyle.tagFont
            label.textColor = .secondaryLabel
            label.backgroundColor = .tertiarySystemFill
            label.textAlignment = .center
            label.layer.cornerRadius = BenchmarkStyle.tagHeight / 2
            label.layer.masksToBounds = true
            tagLabels.append(label)
            contentView.addSubview(label)
        }

        quoteContainer.backgroundColor = .secondarySystemBackground
        quoteContainer.layer.cornerRadius = 10
        quoteContainer.layer.borderWidth = 0.5
        quoteContainer.layer.borderColor = UIColor.separator.cgColor
        quoteAuthorLabel.font = BenchmarkStyle.quoteAuthorFont
        quoteAuthorLabel.textColor = .label
        quoteBodyLabel.font = BenchmarkStyle.quoteBodyFont
        quoteBodyLabel.textColor = .secondaryLabel
        quoteBodyLabel.numberOfLines = 3
        quoteContainer.addSubview(quoteAuthorLabel)
        quoteContainer.addSubview(quoteBodyLabel)
        contentView.addSubview(quoteContainer)

        for image in Self.footerSymbols {
            let iv = UIImageView(image: image)
            iv.tintColor = .secondaryLabel
            iv.contentMode = .scaleAspectFit
            footerIconViews.append(iv)
            contentView.addSubview(iv)

            let lbl = UILabel()
            lbl.font = BenchmarkStyle.footerFont
            lbl.textColor = .secondaryLabel
            footerLabels.append(lbl)
            contentView.addSubview(lbl)
        }

        separatorView.backgroundColor = .separator
        contentView.addSubview(separatorView)
    }

    func configure(_ prepared: HitchlessPreparedItem<HitchlessPostItem>) {
        let item = prepared.item.item
        frames = prepared.frames

        avatarLabel.backgroundColor = BenchmarkStyle.avatarUIColor(index: item.avatarColorIndex)
        avatarLabel.text = item.avatarInitials
        authorLabel.text = item.authorName
        handleLabel.text = item.handle
        badgeLabel.text = item.categoryBadge
        timeLabel.text = item.timeText
        bodyLabel.text = item.bodyText

        for (index, label) in tagLabels.enumerated() {
            if index < item.tags.count {
                label.text = item.tags[index]
                label.isHidden = false
            } else {
                label.isHidden = true
            }
        }

        if let quoteAuthor = item.quoteAuthor, let quoteBody = item.quoteBody {
            quoteContainer.isHidden = false
            quoteAuthorLabel.text = quoteAuthor
            quoteBodyLabel.text = quoteBody
        } else {
            quoteContainer.isHidden = true
        }

        let counts = [item.replyCount, item.repostCount, item.likeCount, item.viewCount]
        for (index, lbl) in footerLabels.enumerated() {
            lbl.text = BenchmarkStyle.formatCount(counts[index])
        }

        // Every row has the same number of replies, so the views are added once and then reused
        if replyViews.isEmpty {
            replyViews = item.replies.map { _ in HitchlessReplyView() }
            replyViews.forEach(contentView.addSubview)
        }
        for (view, reply) in zip(replyViews, item.replies) {
            view.setReply(reply)
        }

        applyFrames()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        applyFrames()
    }

    private func applyFrames() {
        guard let frames else { return }
        avatarLabel.frame = frames.avatar
        authorLabel.frame = frames.author
        handleLabel.frame = frames.handle
        badgeLabel.frame = frames.badge
        timeLabel.frame = frames.time
        bodyLabel.frame = frames.body

        for (index, label) in tagLabels.enumerated() {
            if index < frames.tags.count {
                label.frame = frames.tags[index]
            }
        }

        if let qRect = frames.quoteContainer {
            quoteContainer.frame = qRect
            quoteAuthorLabel.frame = frames.quoteAuthor
            quoteBodyLabel.frame = frames.quoteBody
        }

        for index in 0..<min(footerIconViews.count, frames.footerMetrics.count) {
            let slot = frames.footerMetrics[index]
            footerIconViews[index].frame = CGRect(x: slot.minX, y: slot.minY + 3, width: 14, height: 14)
            footerLabels[index].frame = CGRect(x: slot.minX + 18, y: slot.minY, width: max(0, slot.width - 20), height: slot.height)
        }

        for (view, replyFrames) in zip(replyViews, frames.replies) {
            view.setFrames(replyFrames)
        }

        separatorView.frame = frames.separator
    }
}

private final class HitchlessReplyView: UIView {
    private let avatarLabel = UILabel()
    private let nameLabel = UILabel()
    private let handleLabel = UILabel()
    private let timeLabel = UILabel()
    private let bodyLabel = UILabel()
    private let commentIconView = UIImageView(image: UIImage(systemName: "bubble.left"))
    private let commentLabel = UILabel()
    private let likeIconView = UIImageView(image: UIImage(systemName: "heart"))
    private let likeLabel = UILabel()

    init() {
        super.init(frame: .zero)
        backgroundColor = .secondarySystemBackground
        layer.cornerRadius = BenchmarkStyle.replyCornerRadius
        avatarLabel.font = BenchmarkStyle.replyAvatarFont
        avatarLabel.textColor = .white
        avatarLabel.textAlignment = .center
        avatarLabel.layer.cornerRadius = BenchmarkStyle.replyAvatarSize / 2
        avatarLabel.layer.masksToBounds = true
        nameLabel.font = BenchmarkStyle.replyNameFont
        nameLabel.textColor = .label
        for label in [handleLabel, timeLabel] {
            label.font = BenchmarkStyle.replyDetailFont
            label.textColor = .secondaryLabel
        }
        bodyLabel.font = BenchmarkStyle.replyBodyFont
        bodyLabel.textColor = .label
        bodyLabel.numberOfLines = 0
        for label in [commentLabel, likeLabel] {
            label.font = BenchmarkStyle.footerFont
            label.textColor = .secondaryLabel
        }
        for iconView in [commentIconView, likeIconView] {
            iconView.contentMode = .scaleAspectFit
            iconView.tintColor = .secondaryLabel
        }
        for view in [avatarLabel, nameLabel, handleLabel, timeLabel, bodyLabel, commentIconView, commentLabel, likeIconView, likeLabel] {
            addSubview(view)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    func setReply(_ reply: BenchmarkReply) {
        avatarLabel.text = reply.initials
        avatarLabel.backgroundColor = BenchmarkStyle.avatarColors[reply.avatarColorIndex]
        nameLabel.text = reply.name
        handleLabel.text = reply.handle
        timeLabel.text = reply.timeText
        bodyLabel.text = reply.body
        commentLabel.text = reply.commentText
        likeLabel.text = reply.likeText
    }

    func setFrames(_ frames: HitchlessPostItem.ReplyFrames) {
        frame = frames.container
        avatarLabel.frame = frames.avatar
        nameLabel.frame = frames.name
        handleLabel.frame = frames.handle
        timeLabel.frame = frames.time
        bodyLabel.frame = frames.body
        commentIconView.frame = frames.commentIcon
        commentLabel.frame = frames.comment
        likeIconView.frame = frames.likeIcon
        likeLabel.frame = frames.like
    }
}
