import UIKit

/// Scrolls the list at a constant speed. After a warm-up, it notes when the measured part starts and ends,
/// and saves the times for `benchmark.py`.
@MainActor
final class ScrollDriver {
    private let config: BenchmarkConfig
    private weak var scrollView: UIScrollView?
    private var displayLink: CADisplayLink?
    private var warmupTimer: Timer?
    private var scrollWarmupStart: CFTimeInterval = 0
    private var isMeasuring = false
    private var startTimestamp: CFTimeInterval = 0
    private var lastTimestamp: CFTimeInterval = 0
    private var direction: CGFloat = 1
    private var isStarted = false
    private var isFinished = false
    private let scrollWarmupDuration: TimeInterval = 2.5
    private var measurementStart = Date()

    init(config: BenchmarkConfig) {
        self.config = config
    }

    func attach(to scrollView: UIScrollView) {
        guard self.scrollView !== scrollView else { return }
        self.scrollView = scrollView
        scrollView.showsVerticalScrollIndicator = false
        guard config.autoStart, !isStarted else { return }
        isStarted = true
        scheduleWarmup()
    }

    private func scheduleWarmup() {
        warmupTimer?.invalidate()
        warmupTimer = Timer.scheduledTimer(withTimeInterval: config.warmupSeconds, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.startScrolling()
            }
        }
    }

    private func startScrolling() {
        guard scrollView != nil, !isFinished else { return }
        scrollWarmupStart = 0
        isMeasuring = false
        startTimestamp = 0
        lastTimestamp = 0
        direction = 1

        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 120, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let scrollView else {
            stop()
            return
        }
        let now = link.timestamp
        if scrollWarmupStart == 0 {
            scrollWarmupStart = now
            lastTimestamp = now
            return
        }

        let dt = now - lastTimestamp
        lastTimestamp = now

        if !isMeasuring {
            if now - scrollWarmupStart >= scrollWarmupDuration {
                isMeasuring = true
                startTimestamp = now
                measurementStart = Date()
            }
        } else if now - startTimestamp >= config.durationSeconds {
            saveInterval()
            stop()
            return
        }

        let step = config.speedPointsPerSecond * CGFloat(dt) * direction
        let minY = -scrollView.adjustedContentInset.top
        let maxY = max(minY, scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
        var nextY = scrollView.contentOffset.y + step

        if maxY > minY + 100 {
            if nextY >= maxY {
                nextY = maxY
                direction = -1
            } else if nextY <= minY {
                nextY = minY
                direction = 1
            }
        }

        scrollView.contentOffset = CGPoint(x: scrollView.contentOffset.x, y: nextY)
    }

    func stop() {
        guard !isFinished else { return }
        isFinished = true
        warmupTimer?.invalidate()
        warmupTimer = nil
        displayLink?.invalidate()
        displayLink = nil
    }

    private func saveInterval() {
        let interval = ["start": measurementStart.timeIntervalSince1970, "end": Date().timeIntervalSince1970]
        let url = URL.documentsDirectory.appending(path: "interval.json")
        try? JSONEncoder().encode(interval).write(to: url)
    }
}
