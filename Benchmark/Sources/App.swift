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
    let speedPointsPerSecond: CGFloat
    let durationSeconds: TimeInterval
    let warmupSeconds: TimeInterval
    let itemCount: Int
    let autoStart: Bool

    static func fromArguments(_ args: [String] = ProcessInfo.processInfo.arguments) -> BenchmarkConfig {
        func value(for flag: String) -> String? {
            guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
            return args[idx + 1]
        }

        let mode = value(for: "--mode").flatMap(BenchmarkMode.init(rawValue:)) ?? .hitchless
        let speed = value(for: "--speed").flatMap(Double.init).map { CGFloat($0) } ?? 2000
        let duration = value(for: "--duration").flatMap(Double.init) ?? 12.0
        let warmup = value(for: "--warmup").flatMap(Double.init) ?? 1.5
        let count = value(for: "--count").flatMap(Int.init) ?? 1200
        let autoStart = !args.contains("--manual")
        return BenchmarkConfig(
            mode: mode,
            speedPointsPerSecond: speed,
            durationSeconds: duration,
            warmupSeconds: warmup,
            itemCount: count,
            autoStart: autoStart
        )
    }
}

@main
struct HitchlessBenchmarkApp: App {
    private let config = BenchmarkConfig.fromArguments()
    private let items: [BenchmarkItem]

    init() {
        items = BenchmarkDataGenerator.generate(count: config.itemCount)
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
                Text("\(Int(config.speedPointsPerSecond)) pt/s")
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
