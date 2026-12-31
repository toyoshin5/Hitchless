import UIKit

/// Flicks the list with a finger once per second, starting from a standstill. It notes when the scrolling starts and
/// ends, and saves the times for `benchmark.py`.
@MainActor
final class ScrollDriver {
    private struct Measurement: Encodable {
        let start: TimeInterval
        let end: TimeInterval
        let distance: CGFloat
    }

    private let config: BenchmarkConfig
    private let flickInterval: TimeInterval = 1
    private weak var scrollView: UIScrollView?
    private var displayLink: CADisplayLink?
    private var finger: Finger?
    private var scrollStart: CFTimeInterval?
    private var measurementStart: TimeInterval = 0
    private var startOffset: CGFloat = 0
    private var flickCount = 0
    private var flickStart: TimeInterval = 0

    init(config: BenchmarkConfig) {
        self.config = config
    }

    func attach(to scrollView: UIScrollView) {
        guard self.scrollView !== scrollView else { return }
        self.scrollView = scrollView
        scrollView.showsVerticalScrollIndicator = false
        guard config.autoStart else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            try? await Task.sleep(for: .seconds(config.warmupSeconds))
            startScrolling()
        }
    }

    private func startScrolling() {
        guard let scrollView, let window = scrollView.window else { return }
        finger = Finger(window: window)
        startOffset = scrollView.contentOffset.y
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 120, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let scrollView, let finger else {
            stop()
            return
        }
        if scrollStart == nil {
            measurementStart = Date().timeIntervalSince1970
        }
        let start = scrollStart ?? link.timestamp
        scrollStart = start
        let elapsed = link.timestamp - start

        if elapsed >= Double(config.flickCount) * flickInterval {
            save(distance: scrollView.contentOffset.y - startOffset)
            stop()
            return
        }
        flick(finger, in: scrollView, elapsed: elapsed)
    }

    /// Moves the finger straight up through the middle of the list. The list keeps scrolling after the finger is lifted.
    private func flick(_ finger: Finger, in scrollView: UIScrollView, elapsed: TimeInterval) {
        let center = scrollView.convert(CGPoint(x: scrollView.bounds.midX, y: scrollView.bounds.midY), to: nil)
        func point(at progress: CGFloat) -> CGPoint {
            CGPoint(x: center.x, y: center.y + config.flickDistance * (0.5 - progress))
        }
        if finger.isDown {
            let progress = (elapsed - flickStart) / config.flickDuration
            finger.send(progress < 1 ? .moved : .ended, at: point(at: min(progress, 1)))
        } else if elapsed >= Double(flickCount) * flickInterval {
            flickCount += 1
            flickStart = elapsed
            finger.send(.began, at: point(at: 0))
        }
    }

    private func stop() {
        displayLink?.invalidate()
        displayLink = nil
    }

    private func save(distance: CGFloat) {
        let measurement = Measurement(start: measurementStart, end: Date().timeIntervalSince1970, distance: distance)
        try? JSONEncoder().encode(measurement).write(to: URL.documentsDirectory.appending(path: "interval.json"))
    }
}
