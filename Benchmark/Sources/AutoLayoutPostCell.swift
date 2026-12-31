import UIKit

/// A cell that Auto Layout lays out: labels and images in stack views. A reused cell keeps its views and constraints.
final class AutoLayoutPostCell: UICollectionViewCell {
    private var content: AutoLayoutContent?

    func configure(with post: PostContent) {
        if let content {
            content.update(post)
        } else {
            addContent(post)
        }
    }

    private func addContent(_ post: PostContent) {
        let content = AutoLayoutContent(post)
        self.content = content
        let separator = UIView()
        contentView.backgroundColor = .systemBackground
        separator.backgroundColor = .separator
        for view in [content.view, separator] {
            view.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(view)
        }
        let padding = PostStyle.padding
        let bottom = content.view.bottomAnchor.constraint(equalTo: separator.topAnchor, constant: -padding.bottom)
        // The cell has an estimated height until it has been measured
        bottom.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            content.view.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: padding.left),
            content.view.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -padding.right),
            content.view.topAnchor.constraint(equalTo: contentView.topAnchor, constant: padding.top),
            bottom,
            separator.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            separator.heightAnchor.constraint(equalToConstant: PostStyle.separatorHeight)
        ])
    }
}

/// The views of one part of a post
@MainActor
private final class AutoLayoutContent {
    let view: UIView
    private var children: [AutoLayoutContent] = []
    private let barFill = UIView()
    private var barFillWidth: NSLayoutConstraint?

    init(_ content: PostContent) {
        view = Self.makeView(content)
        switch content {
        case .bar: addBarFill()
        case let .card(inner, padding, _): addInner(inner, padding: padding)
        default: break
        }
        update(content)
    }

    func update(_ content: PostContent) {
        switch content {
        case let .text(text, _, _, _):
            (view as? UILabel)?.text = text
        case let .symbol(name, _, _):
            (view as? UIImageView)?.image = Symbols.image(name)
        case let .circle(_, color):
            view.backgroundColor = color
        case let .bar(level, color):
            barFill.backgroundColor = color
            barFillWidth?.isActive = false
            barFillWidth = barFill.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: level)
            barFillWidth?.isActive = true
        case .spacer:
            break
        case let .row(contents, _, _, _), let .column(contents, _):
            updateChildren(contents)
        case let .card(inner, _, _):
            children[0].update(inner)
        }
    }

    /// Reuses the views that exist, adds the missing ones and hides the rest
    private func updateChildren(_ contents: [PostContent]) {
        for (child, content) in zip(children, contents) {
            child.update(content)
        }
        for content in contents.dropFirst(children.count) {
            let child = AutoLayoutContent(content)
            children.append(child)
            (view as? UIStackView)?.addArrangedSubview(child.view)
        }
        for (index, child) in children.enumerated() where child.view.isHidden != (index >= contents.count) {
            child.view.isHidden = index >= contents.count
        }
    }

    private static func makeView(_ content: PostContent) -> UIView {
        switch content {
        case let .text(_, font, color, lines):
            let label = UILabel()
            label.font = font
            label.textColor = color
            label.numberOfLines = lines
            if lines == 1 {
                label.setContentHuggingPriority(.required, for: .horizontal)
            }
            return label
        case let .symbol(_, size, color):
            let imageView = UIImageView()
            imageView.contentMode = .scaleAspectFit
            imageView.tintColor = color
            imageView.widthAnchor.constraint(equalToConstant: size).isActive = true
            imageView.heightAnchor.constraint(equalToConstant: size).isActive = true
            return imageView
        case let .circle(size, _):
            let circle = UIView()
            circle.layer.cornerRadius = size / 2
            circle.widthAnchor.constraint(equalToConstant: size).isActive = true
            circle.heightAnchor.constraint(equalToConstant: size).isActive = true
            return circle
        case .bar:
            let bar = UIView()
            bar.backgroundColor = .tertiarySystemFill
            bar.layer.cornerRadius = PostContent.barHeight / 2
            bar.heightAnchor.constraint(equalToConstant: PostContent.barHeight).isActive = true
            return bar
        case .spacer:
            let spacer = UIView()
            spacer.setContentHuggingPriority(.fittingSizeLevel, for: .horizontal)
            return spacer
        case let .row(_, spacing, alignsTop, isEqual):
            let stack = UIStackView()
            stack.spacing = spacing
            stack.alignment = alignsTop ? .top : .center
            stack.distribution = isEqual ? .fillEqually : .fill
            return stack
        case let .column(_, spacing):
            let stack = UIStackView()
            stack.axis = .vertical
            stack.spacing = spacing
            return stack
        case let .card(_, _, cornerRadius):
            let card = UIView()
            card.backgroundColor = .secondarySystemBackground
            card.layer.cornerRadius = cornerRadius
            return card
        }
    }

    private func addBarFill() {
        barFill.layer.cornerRadius = PostContent.barHeight / 2
        barFill.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(barFill)
        NSLayoutConstraint.activate([
            barFill.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            barFill.topAnchor.constraint(equalTo: view.topAnchor),
            barFill.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func addInner(_ inner: PostContent, padding: CGFloat) {
        let child = AutoLayoutContent(inner)
        children = [child]
        child.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(child.view)
        NSLayoutConstraint.activate([
            child.view.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: padding),
            child.view.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -padding),
            child.view.topAnchor.constraint(equalTo: view.topAnchor, constant: padding),
            child.view.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -padding)
        ])
    }
}
