import SwiftUI
import UIKit

enum BenchmarkMode: String, CaseIterable {
    case swiftui
    case compositional
    case flow
    case hitchless

    var title: String {
        switch self {
        case .swiftui: "ScrollView + LazyVStack"
        case .compositional: "UICollectionView + CompositionalLayout"
        case .flow: "UICollectionView + FlowLayout"
        case .hitchless: "Hitchless"
        }
    }
}

struct BenchmarkConfig: Sendable {
    let mode: BenchmarkMode
    /// One flick per second. How many times the finger flicks, and how far and how quickly it moves
    let flickCount: Int
    let flickDistance: CGFloat
    let flickDuration: TimeInterval
    let warmupSeconds: TimeInterval
    let itemCount: Int
    /// The number of replies under every post. 0 gives plain posts
    let replyCount: Int
    let autoStart: Bool

    static func fromArguments(_ args: [String] = ProcessInfo.processInfo.arguments) -> BenchmarkConfig {
        func value(for flag: String) -> String? {
            guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
            return args[idx + 1]
        }

        let mode = value(for: "--mode").flatMap(BenchmarkMode.init(rawValue:)) ?? .hitchless
        let flickCount = value(for: "--flicks").flatMap(Int.init) ?? 5
        let flickDistance = value(for: "--flick-distance").flatMap(Double.init) ?? 330
        let flickDuration = value(for: "--flick-duration").flatMap(Double.init) ?? 0.03
        let warmup = value(for: "--warmup").flatMap(Double.init) ?? 1.5
        let count = value(for: "--count").flatMap(Int.init) ?? 600
        let replyCount = value(for: "--replies").flatMap(Int.init) ?? 8
        let autoStart = !args.contains("--manual")
        return BenchmarkConfig(
            mode: mode,
            flickCount: flickCount,
            flickDistance: flickDistance,
            flickDuration: flickDuration,
            warmupSeconds: warmup,
            itemCount: count,
            replyCount: replyCount,
            autoStart: autoStart
        )
    }
}

@main
struct HitchlessBenchmarkApp: App {
    private let config = BenchmarkConfig.fromArguments()
    private let items: [BenchmarkItem]

    init() {
        items = BenchmarkDataGenerator.generate(count: config.itemCount, replyCount: config.replyCount)
    }

    var body: some Scene {
        WindowGroup {
            BenchmarkRootView(config: config, items: items)
                .ignoresSafeArea(.container, edges: .bottom)
        }
    }
}

struct BenchmarkRootView: View {
    let config: BenchmarkConfig
    let items: [BenchmarkItem]
    @State private var selectedMode: BenchmarkMode

    init(config: BenchmarkConfig, items: [BenchmarkItem]) {
        self.config = config
        self.items = items
        _selectedMode = State(initialValue: config.mode)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(selectedMode.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                Text("\(config.flickDistance.formatted()) pt / \(config.flickDuration.formatted()) s")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(uiColor: .systemBackground))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color(uiColor: .separator))
                    .frame(height: 0.5)
            }

            switch selectedMode {
            case .swiftui:
                SwiftUIBenchmarkView(items: items, config: config)
            case .compositional, .flow:
                CollectionViewBenchmarkContainer(items: items, config: config)
            case .hitchless:
                HitchlessBenchmarkContainer(items: items, config: config)
            }
        }
        .background(Color(uiColor: .systemBackground))
    }
}
