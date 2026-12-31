import UIKit

/// Flicks the list with a finger, starting from a standstill, and reports when the flicking started and ended.
@MainActor
final class ScrollDriver {
    struct Flicks {
        let count: Int
        /// The time from the start of one flick to the start of the next, in seconds
        let interval: TimeInterval
        /// How far and how quickly the finger moves in one flick
        let distance: CGFloat
        let duration: TimeInterval
    }

    struct Measurement: Encodable {
        let start: TimeInterval
        let end: TimeInterval
        let distance: CGFloat
    }

    /// Lets the list settle after it has appeared
    private let waitingTime = Duration.seconds(2)
    /// `nil` leaves the scrolling to the user
    private let flicks: Flicks?
    private let onFinish: (Measurement) -> Void
    private weak var scrollView: UIScrollView?
    private var displayLink: CADisplayLink?
    private var finger: Finger?
    private var scrollStart: CFTimeInterval?
    private var measurementStart: TimeInterval = 0
    private var startOffset: CGFloat = 0
    private var flickCount = 0
    private var flickStart: TimeInterval = 0

    init(flicks: Flicks?, onFinish: @escaping (Measurement) -> Void) {
        self.flicks = flicks
        self.onFinish = onFinish
    }

    func attach(to scrollView: UIScrollView) {
        guard self.scrollView !== scrollView else { return }
        self.scrollView = scrollView
        scrollView.showsVerticalScrollIndicator = false
        guard flicks != nil else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            try? await Task.sleep(for: waitingTime)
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
        guard let scrollView, let finger, let flicks else {
            stop()
            return
        }
        if scrollStart == nil {
            measurementStart = Date().timeIntervalSince1970
        }
        let start = scrollStart ?? link.timestamp
        scrollStart = start
        let elapsed = link.timestamp - start

        if elapsed >= Double(flicks.count) * flicks.interval {
            stop()
            onFinish(Measurement(
                start: measurementStart, end: Date().timeIntervalSince1970, distance: scrollView.contentOffset.y - startOffset
            ))
            return
        }
        flick(finger, flicks, in: scrollView, elapsed: elapsed)
    }

    /// Moves the finger straight up through the middle of the list. The list keeps scrolling after the finger is lifted.
    private func flick(_ finger: Finger, _ flicks: Flicks, in scrollView: UIScrollView, elapsed: TimeInterval) {
        let center = scrollView.convert(CGPoint(x: scrollView.bounds.midX, y: scrollView.bounds.midY), to: nil)
        func point(at progress: CGFloat) -> CGPoint {
            CGPoint(x: center.x, y: center.y + flicks.distance * (0.5 - progress))
        }
        if finger.isDown {
            let progress = (elapsed - flickStart) / flicks.duration
            finger.send(progress < 1 ? .moved : .ended, at: point(at: min(progress, 1)))
        } else if elapsed >= Double(flickCount) * flicks.interval {
            flickCount += 1
            flickStart = elapsed
            finger.send(.began, at: point(at: 0))
        }
    }

    private func stop() {
        displayLink?.invalidate()
        displayLink = nil
    }
}
