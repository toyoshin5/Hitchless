import Hitchless
import UIKit

/// A post whose frames Hitchless calculates on a background thread
struct HitchlessPostItem: HitchlessItem {
    struct Metrics: Equatable, Sendable {
        let width: CGFloat
    }

    struct Frames: HitchlessItemFrames {
        let elements: [PostElement]
        let separator: CGRect
        let rowHeight: CGFloat
    }

    let post: Post
    var id: Int { post.id }

    func frames(with metrics: Metrics) -> Frames {
        let padding = PostStyle.padding
        let content = PostContent(post)
        let width = metrics.width - padding.left - padding.right
        let height = content.size(width: width).height
        var elements: [PostElement] = []
        content.place(in: CGRect(x: padding.left, y: padding.top, width: width, height: height), into: &elements)
        let separatorY = padding.top + height + padding.bottom
        return Frames(
            elements: elements,
            separator: CGRect(x: 0, y: separatorY, width: metrics.width, height: PostStyle.separatorHeight),
            rowHeight: separatorY + PostStyle.separatorHeight
        )
    }
}

/// Something to draw, with its frame in the row
struct PostElement: Sendable {
    enum Kind: Sendable {
        case text(String, UIFont, UIColor, lines: Int)
        case symbol(String, UIColor)
        case shape(UIColor, cornerRadius: CGFloat)
    }

    let kind: Kind
    let frame: CGRect
}

/// A cell that only assigns frames. A reused cell keeps its views.
final class HitchlessPostCell: UICollectionViewCell {
    private var labels: [UILabel] = []
    private var imageViews: [UIImageView] = []
    private var shapes: [UIView] = []
    private let separator = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .systemBackground
        separator.backgroundColor = .separator
        contentView.addSubview(separator)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    func configure(_ frames: HitchlessPostItem.Frames) {
        separator.frame = frames.separator
        var labelCount = 0
        var imageCount = 0
        var shapeCount = 0
        for element in frames.elements {
            switch element.kind {
            case let .text(text, font, color, lines):
                let label = reuse(&labels, &labelCount) { view, _ in contentView.addSubview(view) }
                label.font = font
                label.textColor = color
                label.numberOfLines = lines
                label.text = text
                label.frame = element.frame
            case let .symbol(name, color):
                let imageView = reuse(&imageViews, &imageCount) { view, _ in contentView.addSubview(view) }
                imageView.contentMode = .scaleAspectFit
                imageView.image = Symbols.image(name)
                imageView.tintColor = color
                imageView.frame = element.frame
            case let .shape(color, cornerRadius):
                // Shapes stay behind the texts and symbols, in the order in which they were added
                let shape = reuse(&shapes, &shapeCount) { view, index in contentView.insertSubview(view, at: index) }
                shape.backgroundColor = color
                shape.layer.cornerRadius = cornerRadius
                shape.frame = element.frame
            }
        }
        labels.dropFirst(labelCount).forEach { $0.isHidden = true }
        imageViews.dropFirst(imageCount).forEach { $0.isHidden = true }
        shapes.dropFirst(shapeCount).forEach { $0.isHidden = true }
    }

    private func reuse<View: UIView>(_ views: inout [View], _ usedCount: inout Int, add: (View, Int) -> Void) -> View {
        if usedCount == views.count {
            let view = View()
            add(view, usedCount)
            views.append(view)
        }
        let view = views[usedCount]
        view.isHidden = false
        usedCount += 1
        return view
    }
}

// MARK: Calculating the frames

extension PostContent {
    fileprivate func size(width: CGFloat) -> CGSize {
        switch self {
        case let .text(text, font, _, lines):
            if lines == 1 {
                let size = (text as NSString).size(withAttributes: [.font: font])
                return CGSize(width: ceil(size.width), height: ceil(size.height))
            }
            let bounds = (text as NSString).boundingRect(
                with: CGSize(width: width, height: .greatestFiniteMagnitude),
                options: .usesLineFragmentOrigin,
                attributes: [.font: font],
                context: nil
            )
            return CGSize(width: width, height: ceil(bounds.height))
        case let .symbol(_, size, _), let .circle(size, _):
            return CGSize(width: size, height: size)
        case .bar:
            return CGSize(width: width, height: Self.barHeight)
        case .spacer:
            return .zero
        case let .row(contents, spacing, _, isEqual):
            let widths = Self.widths(of: contents, spacing: spacing, isEqual: isEqual, in: width)
            return CGSize(
                width: widths.reduce(0, +) + spacing * CGFloat(contents.count - 1),
                height: zip(contents, widths).map { $0.size(width: $1).height }.max() ?? 0
            )
        case let .column(contents, spacing):
            let heights = contents.map { $0.size(width: width).height }
            return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(contents.count - 1))
        case let .card(content, padding, _):
            let size = content.size(width: width - padding * 2)
            return CGSize(width: size.width + padding * 2, height: size.height + padding * 2)
        }
    }

    fileprivate func place(in frame: CGRect, into elements: inout [PostElement]) {
        switch self {
        case let .text(text, font, color, lines):
            elements.append(PostElement(kind: .text(text, font, color, lines: lines), frame: frame))
        case let .symbol(name, _, color):
            elements.append(PostElement(kind: .symbol(name, color), frame: frame))
        case let .circle(size, color):
            elements.append(PostElement(kind: .shape(color, cornerRadius: size / 2), frame: frame))
        case let .bar(level, color):
            let filled = CGRect(x: frame.minX, y: frame.minY, width: frame.width * level, height: frame.height)
            elements.append(PostElement(kind: .shape(.tertiarySystemFill, cornerRadius: frame.height / 2), frame: frame))
            elements.append(PostElement(kind: .shape(color, cornerRadius: frame.height / 2), frame: filled))
        case .spacer:
            break
        case let .row(contents, spacing, alignsTop, isEqual):
            var x = frame.minX
            for (content, width) in zip(contents, Self.widths(of: contents, spacing: spacing, isEqual: isEqual, in: frame.width)) {
                let height = content.size(width: width).height
                let y = alignsTop ? frame.minY : frame.minY + (frame.height - height) / 2
                content.place(in: CGRect(x: x, y: y, width: width, height: height), into: &elements)
                x += width + spacing
            }
        case let .column(contents, spacing):
            var y = frame.minY
            for content in contents {
                let height = content.size(width: frame.width).height
                content.place(in: CGRect(x: frame.minX, y: y, width: frame.width, height: height), into: &elements)
                y += height + spacing
            }
        case let .card(content, padding, cornerRadius):
            elements.append(PostElement(kind: .shape(.secondarySystemBackground, cornerRadius: cornerRadius), frame: frame))
            content.place(in: frame.insetBy(dx: padding, dy: padding), into: &elements)
        }
    }

    /// Whether the content takes the width that is left in a row
    private var fillsWidth: Bool {
        switch self {
        case let .text(_, _, _, lines): lines != 1
        case .symbol, .circle: false
        case .bar, .spacer: true
        case let .row(contents, _, _, isEqual): isEqual || contents.contains(where: \.fillsWidth)
        case let .column(contents, _): contents.contains(where: \.fillsWidth)
        case let .card(content, _, _): content.fillsWidth
        }
    }

    private static func widths(of contents: [PostContent], spacing: CGFloat, isEqual: Bool, in width: CGFloat) -> [CGFloat] {
        let available = width - spacing * CGFloat(contents.count - 1)
        if isEqual {
            return contents.map { _ in available / CGFloat(contents.count) }
        }
        let fixedWidths = contents.map { $0.fillsWidth ? nil : $0.size(width: available).width }
        let remaining = max(0, available - fixedWidths.compactMap(\.self).reduce(0, +))
        let fillingCount = CGFloat(fixedWidths.count { $0 == nil })
        return fixedWidths.map { $0 ?? remaining / fillingCount }
    }
}
