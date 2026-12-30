import SwiftUI
import UIKit

struct CollectionViewBenchmarkContainer: UIViewControllerRepresentable {
    let items: [BenchmarkItem]
    let config: BenchmarkConfig

    func makeUIViewController(context: Context) -> CollectionViewBenchmarkViewController {
        CollectionViewBenchmarkViewController(items: items, config: config)
    }

    func updateUIViewController(_ uiViewController: CollectionViewBenchmarkViewController, context: Context) {}
}

final class CollectionViewBenchmarkViewController: UIViewController {
    private let items: [BenchmarkItem]
    private let usesFlowLayout: Bool
    private let driver: ScrollDriver
    /// The row heights for the flow layout, calculated before the list appears
    private var heights: [CGFloat] = []
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Int, Int>!

    init(items: [BenchmarkItem], config: BenchmarkConfig) {
        self.items = items
        usesFlowLayout = config.mode == .flow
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

        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: usesFlowLayout ? makeFlowLayout() : makeCompositionalLayout())
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = .systemBackground
        collectionView.delegate = self
        view.addSubview(collectionView)

        let itemsRef = items
        let registration = UICollectionView.CellRegistration<AutoLayoutPostCell, Int> { cell, _, itemID in
            cell.configure(with: itemsRef[itemID])
        }

        dataSource = UICollectionViewDiffableDataSource<Int, Int>(collectionView: collectionView) { collectionView, indexPath, itemID in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: itemID)
        }

        var snapshot = NSDiffableDataSourceSnapshot<Int, Int>()
        snapshot.appendSections([0])
        snapshot.appendItems(items.map(\.id))
        dataSource.apply(snapshot, animatingDifferences: false)

        driver.attach(to: collectionView)
    }

    private func makeCompositionalLayout() -> UICollectionViewLayout {
        let itemSize = NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(1.0),
            heightDimension: .estimated(220)
        )
        let item = NSCollectionLayoutItem(layoutSize: itemSize)
        let groupSize = NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(1.0),
            heightDimension: .estimated(220)
        )
        let group = NSCollectionLayoutGroup.vertical(layoutSize: groupSize, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        return UICollectionViewCompositionalLayout(section: section)
    }

    /// Every row is measured before the list appears, so that no height has to be calculated while scrolling
    private func makeFlowLayout() -> UICollectionViewLayout {
        let sizingCell = AutoLayoutPostCell()
        let fittingSize = CGSize(width: UIScreen.main.bounds.width, height: 0)
        heights = items.map { item in
            sizingCell.configure(with: item)
            return sizingCell.contentView.systemLayoutSizeFitting(
                fittingSize, withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
            ).height
        }
        let layout = UICollectionViewFlowLayout()
        layout.estimatedItemSize = .zero
        layout.minimumLineSpacing = 0
        return layout
    }
}

extension CollectionViewBenchmarkViewController: UICollectionViewDelegateFlowLayout {
    func collectionView(
        _ collectionView: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        CGSize(width: collectionView.bounds.width, height: heights[indexPath.item])
    }
}

private final class AutoLayoutPostCell: UICollectionViewCell {
    private let avatarLabel = UILabel()
    private let authorLabel = UILabel()
    private let handleLabel = UILabel()
    private let badgeLabel = PaddingLabel(inset: UIEdgeInsets(top: 2, left: 6, bottom: 2, right: 6))
    private let timeLabel = UILabel()
    private let bodyLabel = UILabel()
    private let tagsStack = UIStackView()
    private var tagLabels: [PaddingLabel] = []
    private let quoteContainer = UIView()
    private let quoteAuthorLabel = UILabel()
    private let quoteBodyLabel = UILabel()
    private let footerStack = UIStackView()
    private var metricViews: [MetricBadgeView] = []
    private let separatorView = UIView()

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

        avatarLabel.translatesAutoresizingMaskIntoConstraints = false
        avatarLabel.layer.cornerRadius = BenchmarkStyle.avatarSize / 2
        avatarLabel.layer.masksToBounds = true
        avatarLabel.font = BenchmarkStyle.avatarFont
        avatarLabel.textColor = .white
        avatarLabel.textAlignment = .center

        authorLabel.font = BenchmarkStyle.authorFont
        authorLabel.textColor = .label
        authorLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        handleLabel.font = BenchmarkStyle.handleFont
        handleLabel.textColor = .secondaryLabel
        handleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        badgeLabel.font = BenchmarkStyle.badgeFont
        badgeLabel.textColor = .systemBlue
        badgeLabel.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.12)
        badgeLabel.layer.cornerRadius = 6
        badgeLabel.layer.masksToBounds = true
        badgeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        badgeLabel.setContentHuggingPriority(.required, for: .horizontal)

        timeLabel.font = BenchmarkStyle.timeFont
        timeLabel.textColor = .tertiaryLabel
        timeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        timeLabel.setContentHuggingPriority(.required, for: .horizontal)

        let headerSpacer = UIView()
        headerSpacer.setContentHuggingPriority(.fittingSizeLevel, for: .horizontal)

        let headerStack = UIStackView(arrangedSubviews: [authorLabel, handleLabel, badgeLabel, headerSpacer, timeLabel])
        headerStack.axis = .horizontal
        headerStack.alignment = .center
        headerStack.spacing = 6
        headerStack.heightAnchor.constraint(equalToConstant: BenchmarkStyle.headerHeight).isActive = true

        bodyLabel.font = BenchmarkStyle.bodyFont
        bodyLabel.textColor = .label
        bodyLabel.numberOfLines = 0

        tagsStack.axis = .horizontal
        tagsStack.alignment = .center
        tagsStack.spacing = BenchmarkStyle.tagSpacing
        for _ in 0..<3 {
            let label = PaddingLabel(inset: UIEdgeInsets(top: 0, left: BenchmarkStyle.tagHorizontalInset, bottom: 0, right: BenchmarkStyle.tagHorizontalInset))
            label.font = BenchmarkStyle.tagFont
            label.textColor = .secondaryLabel
            label.backgroundColor = .tertiarySystemFill
            label.layer.cornerRadius = BenchmarkStyle.tagHeight / 2
            label.layer.masksToBounds = true
            label.heightAnchor.constraint(equalToConstant: BenchmarkStyle.tagHeight).isActive = true
            label.setContentHuggingPriority(.required, for: .horizontal)
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
            tagLabels.append(label)
            tagsStack.addArrangedSubview(label)
        }
        let tagsSpacer = UIView()
        tagsSpacer.setContentHuggingPriority(.fittingSizeLevel, for: .horizontal)
        tagsStack.addArrangedSubview(tagsSpacer)

        quoteContainer.backgroundColor = .secondarySystemBackground
        quoteContainer.layer.cornerRadius = 10
        quoteContainer.layer.borderWidth = 0.5
        quoteContainer.layer.borderColor = UIColor.separator.cgColor

        quoteAuthorLabel.font = BenchmarkStyle.quoteAuthorFont
        quoteAuthorLabel.textColor = .label
        quoteAuthorLabel.numberOfLines = 1

        quoteBodyLabel.font = BenchmarkStyle.quoteBodyFont
        quoteBodyLabel.textColor = .secondaryLabel
        quoteBodyLabel.numberOfLines = 3

        let quoteStack = UIStackView(arrangedSubviews: [quoteAuthorLabel, quoteBodyLabel])
        quoteStack.axis = .vertical
        quoteStack.spacing = 4
        quoteStack.translatesAutoresizingMaskIntoConstraints = false
        quoteContainer.addSubview(quoteStack)

        footerStack.axis = .horizontal
        footerStack.distribution = .equalSpacing
        footerStack.alignment = .center
        footerStack.heightAnchor.constraint(equalToConstant: BenchmarkStyle.footerHeight).isActive = true
        let iconNames = ["bubble.left", "arrow.2.squarepath", "heart", "chart.bar"]
        for name in iconNames {
            let mv = MetricBadgeView(systemName: name)
            metricViews.append(mv)
            footerStack.addArrangedSubview(mv)
        }

        let rightStack = UIStackView(arrangedSubviews: [headerStack, bodyLabel, tagsStack, quoteContainer, footerStack])
        rightStack.axis = .vertical
        rightStack.spacing = 8
        rightStack.setCustomSpacing(6, after: headerStack)
        rightStack.setCustomSpacing(10, after: quoteContainer)
        rightStack.translatesAutoresizingMaskIntoConstraints = false

        separatorView.backgroundColor = .separator
        separatorView.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(avatarLabel)
        contentView.addSubview(rightStack)
        contentView.addSubview(separatorView)

        NSLayoutConstraint.activate([
            avatarLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: BenchmarkStyle.horizontalPadding),
            avatarLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: BenchmarkStyle.verticalPadding),
            avatarLabel.widthAnchor.constraint(equalToConstant: BenchmarkStyle.avatarSize),
            avatarLabel.heightAnchor.constraint(equalToConstant: BenchmarkStyle.avatarSize),

            rightStack.leadingAnchor.constraint(equalTo: avatarLabel.trailingAnchor, constant: BenchmarkStyle.avatarSpacing),
            rightStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -BenchmarkStyle.horizontalPadding),
            rightStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: BenchmarkStyle.verticalPadding),
            rightStack.bottomAnchor.constraint(equalTo: separatorView.topAnchor, constant: -BenchmarkStyle.verticalPadding),

            quoteStack.leadingAnchor.constraint(equalTo: quoteContainer.leadingAnchor, constant: BenchmarkStyle.quotePadding),
            quoteStack.trailingAnchor.constraint(equalTo: quoteContainer.trailingAnchor, constant: -BenchmarkStyle.quotePadding),
            quoteStack.topAnchor.constraint(equalTo: quoteContainer.topAnchor, constant: BenchmarkStyle.quotePadding),
            quoteStack.bottomAnchor.constraint(equalTo: quoteContainer.bottomAnchor, constant: -BenchmarkStyle.quotePadding),

            separatorView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            separatorView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            separatorView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            separatorView.heightAnchor.constraint(equalToConstant: BenchmarkStyle.separatorHeight)
        ])
    }

    func configure(with item: BenchmarkItem) {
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
        for (index, mv) in metricViews.enumerated() {
            mv.setCount(counts[index])
        }
    }
}

private final class PaddingLabel: UILabel {
    private let inset: UIEdgeInsets

    init(inset: UIEdgeInsets) {
        self.inset = inset
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: inset))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + inset.left + inset.right, height: size.height + inset.top + inset.bottom)
    }
}

private final class MetricBadgeView: UIView {
    private static var symbolCache: [String: UIImage] = [:]
    private let imageView = UIImageView()
    private let label = UILabel()

    init(systemName: String) {
        super.init(frame: .zero)
        let image: UIImage?
        if let cached = Self.symbolCache[systemName] {
            image = cached
        } else {
            let config = UIImage.SymbolConfiguration(pointSize: 12, weight: .regular)
            let created = UIImage(systemName: systemName, withConfiguration: config)
            if let created { Self.symbolCache[systemName] = created }
            image = created
        }
        imageView.image = image
        imageView.tintColor = .secondaryLabel
        imageView.contentMode = .scaleAspectFit

        label.font = BenchmarkStyle.footerFont
        label.textColor = .secondaryLabel

        let stack = UIStackView(arrangedSubviews: [imageView, label])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    func setCount(_ count: Int) {
        label.text = BenchmarkStyle.formatCount(count)
    }
}
