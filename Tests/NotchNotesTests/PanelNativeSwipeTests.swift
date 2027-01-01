import AppKit
import XCTest
@testable import NotchNotes

@MainActor
final class PanelNativeSwipeTests: XCTestCase {
    func testFirstHorizontalSampleStartsNativeTrackingWithoutAnApplicationDistanceFloor() {
        let handler = PanelGestureHandler(isSwipeNavigationEnabled: { true })
        let event = NativeSwipeEvent(x: 1)

        XCTAssertTrue(handler.handle(event))
        XCTAssertEqual(event.trackingCalls, 1,
                       "AppKit must receive the initial horizontal sample instead of waiting for an app-specific distance")
        XCTAssertTrue(event.trackingOptions.contains(.lockDirection))
        XCTAssertTrue(event.trackingOptions.contains(.clampGestureAmount))
    }

    func testNativeBoundsFollowRawAmountSignForBothDirectionsAndScrollingPreferences() {
        for direction in [PanelGestureHandler.SwipeDirection.left, .right] {
            for inverted in [true, false] {
                let handler = PanelGestureHandler(isSwipeNavigationEnabled: { true })
                handler.canSwipe = { _ in true }
                var progress: CGFloat = 0
                handler.onSwipeProgress = { progress = $0 }
                let sign = direction.rawValue * (inverted ? 1 : -1)
                let event = NativeSwipeEvent(x: sign, inverted: inverted)

                XCTAssertTrue(handler.handle(event))
                XCTAssertEqual(handler.activeSwipeDirection, direction)
                XCTAssertEqual(event.trackingOptions, [.lockDirection, .clampGestureAmount])
                XCTAssertEqual(event.minimumAmount, sign < 0 ? -1 : 0)
                XCTAssertEqual(event.maximumAmount, sign > 0 ? 1 : 0)
                event.deliver(amount: sign * 0.3, phase: .changed)
                XCTAssertEqual(progress, 0.3, accuracy: 0.001,
                               "AppKit's signed amount must become positive progress for the selected action")
                handler.cancel()
            }
        }
    }

    func testNativeCompletionCommitsAShortSwipeOnceWithoutTreatingPhysicalReleaseAsCompletion() {
        let handler = PanelGestureHandler(isSwipeNavigationEnabled: { true })
        var committed = 0
        var progress: CGFloat = 0
        handler.onSwipe = { committed += 1 }
        handler.onSwipeProgress = { progress = $0 }
        let event = NativeSwipeEvent(x: 1)

        XCTAssertTrue(handler.handle(event))
        XCTAssertEqual(event.trackingCalls, 1)
        event.deliver(amount: 0.02, phase: .began)
        event.deliver(amount: 0.08, phase: .ended)
        XCTAssertEqual(committed, 0, "The physical gesture ends before AppKit's completion animation")

        event.deliver(amount: 0.6)
        XCTAssertEqual(progress, 0.6, accuracy: 0.001,
                       "Native settling callbacks must continue to update the visible transition")
        event.deliver(amount: 1, complete: true)
        XCTAssertEqual(committed, 1,
                       "A native successful endpoint must commit even though the raw first delta was only one point")
        XCTAssertEqual(progress, 0)
        XCTAssertNil(handler.activeSwipeDirection)
        event.deliver(amount: 1, complete: true)
        XCTAssertEqual(committed, 1)
    }

    func testNativeCancellationFinishesAtTheOriginWithoutNavigation() {
        let handler = PanelGestureHandler(isSwipeNavigationEnabled: { true })
        var committed = 0
        var cancelled = 0
        var progress: CGFloat = 0
        handler.onSwipe = { committed += 1 }
        handler.onSwipeCancelled = { cancelled += 1 }
        handler.onSwipeProgress = { progress = $0 }
        let event = NativeSwipeEvent(x: 1)

        XCTAssertTrue(handler.handle(event))
        event.deliver(amount: 0.15, phase: .began)
        event.deliver(amount: 0.08, phase: .cancelled)
        XCTAssertEqual(cancelled, 0, "AppKit must finish the cancellation animation before tearing down the transition")
        event.deliver(amount: 0, complete: true)
        XCTAssertEqual(committed, 0)
        XCTAssertEqual(cancelled, 1)
        XCTAssertEqual(progress, 0)
        XCTAssertNil(handler.activeSwipeDirection)
    }

    func testExplicitCancellationStopsStaleNativeCallbacksAndNextGestureStartsImmediately() {
        let handler = PanelGestureHandler(isSwipeNavigationEnabled: { true })
        var committed = 0
        var cancelled = 0
        var progress: CGFloat = 0
        handler.onSwipe = { committed += 1 }
        handler.onSwipeCancelled = { cancelled += 1 }
        handler.onSwipeProgress = { progress = $0 }
        let first = NativeSwipeEvent(x: 1)

        XCTAssertTrue(handler.handle(first))
        first.deliver(amount: 0.1, phase: .began)
        handler.cancel()
        XCTAssertEqual(cancelled, 1)
        XCTAssertTrue(first.deliver(amount: 0.4, phase: .changed), "A cancelled callback must ask AppKit to stop")
        XCTAssertEqual(progress, 0)

        let second = NativeSwipeEvent(x: 1)
        XCTAssertTrue(handler.handle(second))
        XCTAssertEqual(second.trackingCalls, 1)
        XCTAssertTrue(first.deliver(amount: 1, complete: true))
        XCTAssertEqual(committed, 0, "The previous callback must not complete the new gesture")
        second.deliver(amount: 0.2, phase: .began)
        second.deliver(amount: 1, complete: true)
        XCTAssertEqual(committed, 1)
        XCTAssertEqual(cancelled, 1)
    }

    func testProgressCanCancelItsOwnNativeCallbackWithoutCommittingOrLeavingTrackingActive() {
        for complete in [false, true] {
            let handler = PanelGestureHandler(isSwipeNavigationEnabled: { true })
            var committed = 0
            var cancelled = 0
            handler.onSwipe = { committed += 1 }
            handler.onSwipeCancelled = { cancelled += 1 }
            handler.onSwipeProgress = { progress in
                if progress > 0 { handler.cancel() }
            }
            let event = NativeSwipeEvent(x: 1)

            XCTAssertTrue(handler.handle(event))
            XCTAssertTrue(event.deliver(amount: complete ? 1 : 0.5,
                                        phase: complete ? .ended : .changed, complete: complete),
                          "The callback that triggered cancellation must ask AppKit to stop immediately")
            XCTAssertEqual(committed, 0)
            XCTAssertEqual(cancelled, 1)
            XCTAssertNil(handler.activeSwipeDirection)
            XCTAssertTrue(event.deliver(amount: 1, complete: true))
            XCTAssertEqual(committed, 0)
        }
    }

    func testNonfiniteNativeCompletionCancelsAndAllowsTheNextGesture() {
        for amount in [CGFloat.nan, .infinity, -.infinity] {
            let handler = PanelGestureHandler(isSwipeNavigationEnabled: { true })
            var committed = 0
            var cancelled = 0
            handler.onSwipe = { committed += 1 }
            handler.onSwipeCancelled = { cancelled += 1 }
            let first = NativeSwipeEvent(x: 1)

            XCTAssertTrue(handler.handle(first))
            first.deliver(amount: 0.2, phase: .changed)
            XCTAssertTrue(first.deliver(amount: amount, complete: true))
            XCTAssertNil(handler.activeSwipeDirection)
            XCTAssertEqual(cancelled, 1)
            XCTAssertEqual(committed, 0)

            let second = NativeSwipeEvent(x: 1)
            XCTAssertTrue(handler.handle(second))
            second.deliver(amount: 1, phase: .ended, complete: true)
            XCTAssertEqual(committed, 1, "An invalid completion must release the old tracking token")
        }
    }

    func testOwnedWheelSamplesDoNotAdvanceOrFinishTheNativeTransition() {
        let handler = PanelGestureHandler(isSwipeNavigationEnabled: { true })
        var committed = 0
        var progress: CGFloat = 0
        handler.onSwipe = { committed += 1 }
        handler.onSwipeProgress = { progress = $0 }
        let event = NativeSwipeEvent(x: 1)

        XCTAssertTrue(handler.handle(event))
        event.deliver(amount: 0.2, phase: .changed)
        XCTAssertTrue(handler.handle(NativeSwipeEvent(phase: .changed, x: 1_000)))
        XCTAssertEqual(progress, 0.2, accuracy: 0.001)
        XCTAssertTrue(handler.handle(NativeSwipeEvent(phase: .ended, x: 1_000)))
        XCTAssertEqual(progress, 0.2, accuracy: 0.001)
        XCTAssertEqual(committed, 0, "Raw wheel release must not bypass AppKit's outcome and settling callbacks")
        event.deliver(amount: 1, phase: .ended, complete: true)
        XCTAssertEqual(committed, 1)
    }

    func testVerticalMomentumAndRejectedOriginsDoNotStartNativeSwipeTracking() {
        let handler = PanelGestureHandler(isSwipeNavigationEnabled: { true })
        let vertical = NativeSwipeEvent(x: 1, y: 10)
        XCTAssertFalse(handler.handle(vertical))
        XCTAssertEqual(vertical.trackingCalls, 0)

        let momentum = NativeSwipeEvent(phase: [], momentum: .began, x: 20)
        XCTAssertFalse(handler.handle(momentum))
        XCTAssertEqual(momentum.trackingCalls, 0)

        var overPanel = false
        handler.canBeginSwipe = { _ in overPanel }
        let outside = NativeSwipeEvent(x: 1)
        XCTAssertFalse(handler.handle(outside))
        overPanel = true
        let movedInside = NativeSwipeEvent(phase: .changed, x: 20)
        XCTAssertFalse(handler.handle(movedInside), "Moving the pointer must not acquire an already rejected gesture")
        XCTAssertEqual(outside.trackingCalls, 0)
        XCTAssertEqual(movedInside.trackingCalls, 0)
    }
}

private final class NativeSwipeEvent: NSEvent {
    typealias TrackingCallback = (CGFloat, NSEvent.Phase, Bool, UnsafeMutablePointer<ObjCBool>) -> Void

    private let scrollPhase: NSEvent.Phase
    private let momentum: NSEvent.Phase
    private let x: CGFloat
    private let y: CGFloat
    private let inverted: Bool
    private var callback: TrackingCallback?
    private(set) var trackingCalls = 0
    private(set) var trackingOptions: NSEvent.SwipeTrackingOptions = []
    private(set) var minimumAmount: CGFloat = 0
    private(set) var maximumAmount: CGFloat = 0

    init(phase: NSEvent.Phase = .began, momentum: NSEvent.Phase = [], x: CGFloat,
         y: CGFloat = 0, inverted: Bool = true) {
        scrollPhase = phase
        self.momentum = momentum
        self.x = x
        self.y = y
        self.inverted = inverted
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var type: NSEvent.EventType { .scrollWheel }
    override var phase: NSEvent.Phase { scrollPhase }
    override var momentumPhase: NSEvent.Phase { momentum }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
    override var scrollingDeltaX: CGFloat { x }
    override var scrollingDeltaY: CGFloat { y }
    override var deltaX: CGFloat { x }
    override var deltaY: CGFloat { y }
    override var hasPreciseScrollingDeltas: Bool { true }
    override var isDirectionInvertedFromDevice: Bool { inverted }

    override func trackSwipeEvent(options: NSEvent.SwipeTrackingOptions = [],
                                  dampenAmountThresholdMin minDampenThreshold: CGFloat,
                                  max maxDampenThreshold: CGFloat,
                                  usingHandler trackingHandler: @escaping TrackingCallback) {
        trackingCalls += 1
        trackingOptions = options
        minimumAmount = minDampenThreshold
        maximumAmount = maxDampenThreshold
        callback = trackingHandler
    }

    // Keep the callback after completion to exercise delayed callbacks from an obsolete sequence.
    @discardableResult
    func deliver(amount: CGFloat, phase: NSEvent.Phase = [], complete: Bool = false) -> Bool {
        guard let callback else { return false }
        var stop = ObjCBool(false)
        callback(amount, phase, complete, &stop)
        return stop.boolValue
    }
}
