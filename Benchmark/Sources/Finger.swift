import UIKit

/// Sends the app the touches of one finger, so that every run repeats exactly the same flicks.
///
/// UIKit has no public way to create touches. This uses private API and belongs in this benchmark only, never in an app you ship.
@MainActor
final class Finger {
    private typealias SetObject = @convention(c) (NSObject, Selector, NSObject?) -> Void
    private typealias SetInteger = @convention(c) (NSObject, Selector, Int) -> Void
    private typealias SetBool = @convention(c) (NSObject, Selector, Bool) -> Void
    private typealias SetDouble = @convention(c) (NSObject, Selector, Double) -> Void
    private typealias SetLocation = @convention(c) (NSObject, Selector, CGPoint, Bool) -> Void
    private typealias AddTouch = @convention(c) (NSObject, Selector, NSObject, Bool) -> Void
    private typealias SetHardwareEvent = @convention(c) (NSObject, Selector, UnsafeRawPointer) -> Void

    private typealias MakeHand = @convention(c) (
        CFAllocator?, UInt64, UInt32, UInt32, UInt32, UInt32, UInt32, Double, Double, Double, Double, Double, UInt8, UInt8, UInt32
    ) -> UnsafeRawPointer
    private typealias MakeFinger = @convention(c) (
        CFAllocator?, UInt64, UInt32, UInt32, UInt32, Double, Double, Double, Double, Double, Double, Double, Double, Double, Double,
        UInt8, UInt8, UInt32
    ) -> UnsafeRawPointer
    private typealias SetField = @convention(c) (UnsafeRawPointer, UInt32, Int32) -> Void
    private typealias Append = @convention(c) (UnsafeRawPointer, UnsafeRawPointer, UInt32) -> Void

    private let window: UIWindow
    private let hardware = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
    private var touch: UITouch?

    init(window: UIWindow) {
        self.window = window
    }

    var isDown: Bool { touch != nil }

    /// Puts the finger down (`.began`), moves it (`.moved`) or lifts it (`.ended`). The point is in window coordinates.
    func send(_ phase: UITouch.Phase, at point: CGPoint) {
        let touch = touch ?? UITouch()
        if phase == .began {
            let view = window.hitTest(point, with: nil)
            call(touch, "setWindow:", SetObject.self) { $0(touch, $1, window) }
            call(touch, "setTapCount:", SetInteger.self) { $0(touch, $1, 1) }
            call(touch, "setView:", SetObject.self) { $0(touch, $1, view) }
            call(touch, "setGestureView:", SetObject.self) { $0(touch, $1, view) }
            call(touch, "_setIsFirstTouchForView:", SetBool.self) { $0(touch, $1, true) }
        }
        call(touch, "_setLocationInWindow:resetPrevious:", SetLocation.self) { $0(touch, $1, point, phase == .began) }
        call(touch, "setPhase:", SetInteger.self) { $0(touch, $1, phase.rawValue) }
        call(touch, "setTimestamp:", SetDouble.self) { $0(touch, $1, ProcessInfo.processInfo.systemUptime) }

        let application = UIApplication.shared
        guard let event = application.perform(NSSelectorFromString("_touchesEvent"))?.takeUnretainedValue() as? UIEvent else {
            fatalError("This iOS version cannot create touches")
        }
        let hardwareEvent = makeHardwareEvent(phase, at: point)
        call(touch, "_setHidEvent:", SetHardwareEvent.self) { $0(touch, $1, hardwareEvent) }
        event.perform(NSSelectorFromString("_clearTouches"))
        call(event, "_setHIDEvent:", SetHardwareEvent.self) { $0(event, $1, hardwareEvent) }
        call(event, "_addTouch:forDelayedDelivery:", AddTouch.self) { $0(event, $1, touch, false) }
        application.sendEvent(event)
        Unmanaged<CFTypeRef>.fromOpaque(hardwareEvent).release()
        self.touch = phase == .ended ? nil : touch
    }

    private func call<Method>(_ object: NSObject, _ name: String, _: Method.Type, body: (Method, Selector) -> Void) {
        let selector = NSSelectorFromString(name)
        guard object.responds(to: selector) else { return }
        body(unsafeBitCast(object.method(for: selector), to: Method.self), selector)
    }

    private func hardwareFunction<Function>(_ name: String, _: Function.Type) -> Function {
        unsafeBitCast(dlsym(hardware, name), to: Function.self)
    }

    /// The event that the touch screen would send: a hand with one finger
    private func makeHardwareEvent(_ phase: UITouch.Phase, at point: CGPoint) -> UnsafeRawPointer {
        let time = mach_absolute_time()
        let isTouching: UInt8 = phase == .ended ? 0 : 1
        let changes: UInt32 = phase == .moved ? 0b100 : 0b011
        let isDisplayIntegrated: UInt32 = 0xB0019
        let hand = hardwareFunction("IOHIDEventCreateDigitizerEvent", MakeHand.self)(
            kCFAllocatorDefault, time, 35, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 1, 0
        )
        let finger = hardwareFunction("IOHIDEventCreateDigitizerFingerEventWithQuality", MakeFinger.self)(
            kCFAllocatorDefault, time, 1, 2, changes, point.x, point.y, 0, 0, 0, 5, 5, 1, 1, 1, isTouching, isTouching, 0
        )
        for event in [hand, finger] {
            hardwareFunction("IOHIDEventSetIntegerValue", SetField.self)(event, isDisplayIntegrated, 1)
        }
        hardwareFunction("IOHIDEventAppendEvent", Append.self)(hand, finger, 0)
        Unmanaged<CFTypeRef>.fromOpaque(finger).release()
        return hand
    }
}
