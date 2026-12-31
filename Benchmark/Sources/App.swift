import SwiftUI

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

struct BenchmarkConfig {
    /// The approaches to run, one after another. Every run starts with new views at the top of the list
    let modes: [BenchmarkMode]
    let postCount: Int
    let flicks: ScrollDriver.Flicks
    /// Shows the first approach without flicking, to scroll it by hand
    let isManual: Bool

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        func value(for flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        func number(for flag: String, default defaultValue: Double) -> Double {
            value(for: flag).flatMap(Double.init) ?? defaultValue
        }

        let modes = value(for: "--modes")?.split(separator: ",").compactMap { BenchmarkMode(rawValue: String($0)) } ?? []
        self.modes = modes.isEmpty ? [.hitchless] : modes
        postCount = value(for: "--count").flatMap(Int.init) ?? 600
        flicks = ScrollDriver.Flicks(
            count: value(for: "--flicks").flatMap(Int.init) ?? 6,
            interval: number(for: "--flick-interval", default: 0.5),
            distance: number(for: "--flick-distance", default: 330),
            duration: number(for: "--flick-duration", default: 0.03)
        )
        isManual = arguments.contains("--manual")
    }
}

@main
struct HitchlessBenchmarkApp: App {
    private let config = BenchmarkConfig()
    private let posts: [Post]

    init() {
        posts = Post.timeline(count: config.postCount)
        try? FileManager.default.removeItem(at: BenchmarkView.resultsURL)
    }

    var body: some Scene {
        WindowGroup {
            BenchmarkView(config: config, posts: posts)
                .ignoresSafeArea(.container, edges: .bottom)
        }
    }
}

/// Runs the approaches in order and saves the result of every run for `benchmark.py`
struct BenchmarkView: View {
    static let resultsURL = URL.documentsDirectory.appending(path: "runs.json")

    private struct Run: Encodable {
        let mode: String
        let measurement: ScrollDriver.Measurement
    }

    let config: BenchmarkConfig
    let posts: [Post]
    @State private var index = 0
    @State private var isResting = false
    @State private var runs: [Run] = []

    var body: some View {
        if isResting {
            Color(uiColor: .systemBackground)
        } else {
            ApproachView(mode: config.modes[index], posts: posts, flicks: config.isManual ? nil : config.flicks, onFinish: finishRun)
                .id(index)
        }
    }

    private func finishRun(_ measurement: ScrollDriver.Measurement) {
        runs.append(Run(mode: config.modes[index].rawValue, measurement: measurement))
        try? JSONEncoder().encode(runs).write(to: Self.resultsURL)
        guard index + 1 < config.modes.count else { return }
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            isResting = true
            try? await Task.sleep(for: .seconds(0.4))
            index += 1
            isResting = false
        }
    }
}

private struct ApproachView: View {
    let mode: BenchmarkMode
    let posts: [Post]
    @State private var driver: ScrollDriver

    init(mode: BenchmarkMode, posts: [Post], flicks: ScrollDriver.Flicks?, onFinish: @escaping (ScrollDriver.Measurement) -> Void) {
        self.mode = mode
        self.posts = posts
        _driver = State(initialValue: ScrollDriver(flicks: flicks, onFinish: onFinish))
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(mode.title)
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            Divider()

            switch mode {
            case .swiftui:
                SwiftUIBenchmarkView(posts: posts, driver: driver)
            case .compositional, .flow:
                CollectionViewBenchmarkContainer(posts: posts, usesFlowLayout: mode == .flow, driver: driver)
            case .hitchless:
                HitchlessBenchmarkContainer(posts: posts, driver: driver)
            }
        }
        .background(Color(uiColor: .systemBackground))
    }
}
