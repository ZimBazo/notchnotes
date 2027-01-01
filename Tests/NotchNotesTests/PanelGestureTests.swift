import AppKit
import XCTest
@testable import NotchNotes

@MainActor
final class PanelGestureTests: XCTestCase {
    func testNextGestureStartsImmediatelyWhileThePreviousNativeReleaseSettles() {
        for cancelled in [false, true] {
            let fixture = SwipeFixture()
            var committed = 0
            var cancellations = 0
            fixture.handler.onSwipe = { committed += 1 }
            fixture.handler.onSwipeCancelled = { cancellations += 1 }
            let first = GestureEvent(.scrollWheel, phase: .began, x: 1)
            XCTAssertTrue(fixture.handler.handle(first))
            first.deliver(amount: 0.2, phase: cancelled ? .cancelled : .ended)

            let second = GestureEvent(.scrollWheel, phase: .began, x: 1)
            XCTAssertTrue(fixture.handler.handle(second))
            XCTAssertEqual(fixture.started, 2)
            XCTAssertEqual(committed, cancelled ? 0 : 1)
            XCTAssertEqual(cancellations, cancelled ? 1 : 0)
            XCTAssertTrue(first.deliver(amount: 1, complete: true),
                          "AppKit must stop callbacks from the previous transition")
            fixture.handler.cancel()
        }
    }

    func testAcceptedSwipeOriginRemainsLatchedWhileDirectionIsResolving() {
        for beginsWithMayBegin in [true, false] {
            let fixture = SwipeFixture()
            var isOverTarget = true
            var progress: CGFloat = 0
            fixture.handler.canBeginSwipe = { _ in isOverTarget }
            fixture.handler.onSwipeProgress = { progress = $0 }
            if beginsWithMayBegin {
                XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, phase: .mayBegin)))
                isOverTarget = false
            }
            XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, phase: .began)))
            isOverTarget = false
            let movement = GestureEvent(.scrollWheel, phase: .changed, x: 1)
            XCTAssertTrue(fixture.handler.handle(movement))
            movement.deliver(amount: 0.25, phase: .changed)
            XCTAssertEqual(fixture.started, 1)
            XCTAssertEqual(progress, 0.25, accuracy: 0.0001)
            fixture.handler.cancel()
        }
    }

    func testBidirectionalTrackingExposesPhysicalDirectionUntilTheReleasedSwipeSettles() {
        for inverted in [true, false] {
            for direction in [PanelGestureHandler.SwipeDirection.left, .right] {
                let fixture = SwipeFixture()
                fixture.handler.canSwipe = { _ in true }
                var began: [PanelGestureHandler.SwipeDirection?] = []
                var committed: [PanelGestureHandler.SwipeDirection?] = []
                var progress: CGFloat = 0
                fixture.handler.onSwipeBegan = {
                    began.append(fixture.handler.activeSwipeDirection)
                    return true
                }
                fixture.handler.onSwipeProgress = {
                    progress = $0
                    if $0 > 0 { XCTAssertEqual(fixture.handler.activeSwipeDirection, direction) }
                }
                fixture.handler.onSwipe = {
                    committed.append(fixture.handler.activeSwipeDirection)
                    XCTAssertEqual(progress, 1)
                }
                let sign = direction.rawValue * (inverted ? 1 : -1)
                let event = GestureEvent(.scrollWheel, phase: .began, x: sign, inverted: inverted)
                XCTAssertTrue(fixture.handler.handle(event))
                XCTAssertEqual(began, [direction])
                event.deliver(amount: sign * 0.2, phase: .changed)
                XCTAssertEqual(progress, 0.2, accuracy: 0.0001)
                XCTAssertTrue(committed.isEmpty)
                XCTAssertTrue(event.deliver(amount: sign * 0.8, phase: .ended))
                XCTAssertTrue(committed.isEmpty, "Physical release must preserve the current frame before settling")
                let deadline = ProcessInfo.processInfo.systemUptime + 0.25
                while fixture.handler.activeSwipeDirection != nil && ProcessInfo.processInfo.systemUptime < deadline {
                    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002))
                }
                XCTAssertEqual(committed, [direction])
                XCTAssertNil(fixture.handler.activeSwipeDirection)
                XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, phase: .changed,
                                                                  x: -sign * 80, inverted: inverted)))
            }
        }
    }

    func testBidirectionalReversalCancelsTheSelectedActionRatherThanStartingItsOpposite() {
        let fixture = SwipeFixture()
        fixture.handler.canSwipe = { _ in true }
        var cancelled: [PanelGestureHandler.SwipeDirection?] = []
        var committed: [PanelGestureHandler.SwipeDirection?] = []
        fixture.handler.onSwipeCancelled = { cancelled.append(fixture.handler.activeSwipeDirection) }
        fixture.handler.onSwipe = { committed.append(fixture.handler.activeSwipeDirection) }
        let first = GestureEvent(.scrollWheel, phase: .began, x: 1)
        XCTAssertTrue(fixture.handler.handle(first))
        first.deliver(amount: 0.7, phase: .changed)
        first.deliver(amount: 0.2, phase: .changed)
        XCTAssertEqual(fixture.handler.activeSwipeDirection, .right)
        first.deliver(amount: 0, phase: .cancelled, complete: true)
        XCTAssertEqual(cancelled, [.right])
        XCTAssertTrue(committed.isEmpty)
        let second = GestureEvent(.scrollWheel, phase: .began, x: -1)
        XCTAssertTrue(fixture.handler.handle(second))
        second.deliver(amount: -1, phase: .ended, complete: true)
        XCTAssertEqual(committed, [.left])
        XCTAssertEqual(fixture.started, 2)
    }

    func testDiscreteBidirectionalSwipesExposePhysicalDirectionAndRespectAvailability() {
        let fixture = SwipeFixture()
        fixture.systemSwipeEnabled = false
        var allowed = false
        var directions: [PanelGestureHandler.SwipeDirection?] = []
        fixture.handler.canSwipe = { _ in allowed }
        fixture.handler.onSwipe = { directions.append(fixture.handler.activeSwipeDirection) }
        for direction in [PanelGestureHandler.SwipeDirection.left, .right] {
            allowed = false
            XCTAssertFalse(fixture.handler.handle(GestureEvent(.swipe, x: -direction.rawValue)))
            allowed = true
            XCTAssertTrue(fixture.handler.handle(GestureEvent(.swipe, x: -direction.rawValue)))
            XCTAssertEqual(directions.last ?? nil, direction)
            XCTAssertNil(fixture.handler.activeSwipeDirection)
        }
    }

    func testBeginningPanelPullCanClearTransientStateWithoutLosingTheNativeDirection() {
        let fixture = SwipeFixture()
        fixture.handler.canSwipe = { _ in true }
        var progress: CGFloat = 0
        fixture.handler.onSwipeProgress = { progress = $0 }
        fixture.handler.onSwipeBegan = {
            XCTAssertEqual(fixture.handler.activeSwipeDirection, .left)
            fixture.handler.cancel()
            return true
        }
        let event = GestureEvent(.scrollWheel, phase: .began, x: -1)
        XCTAssertTrue(fixture.handler.handle(event))
        XCTAssertEqual(fixture.handler.activeSwipeDirection, .left)
        event.deliver(amount: -0.2, phase: .changed)
        XCTAssertEqual(progress, 0.2, accuracy: 0.0001)
        event.deliver(amount: -1, phase: .ended, complete: true)
        XCTAssertNil(fixture.handler.activeSwipeDirection)
    }

    func testExplicitCancellationIsIdempotentAndDropsRemainingNativeSamples() {
        let fixture = SwipeFixture()
        var progress: CGFloat = 0
        var cancelledAt: [CGFloat] = []
        fixture.handler.onSwipeProgress = { progress = $0 }
        fixture.handler.onSwipeCancelled = { cancelledAt.append(progress) }
        let event = GestureEvent(.scrollWheel, phase: .began, x: 1)
        XCTAssertTrue(fixture.handler.handle(event))
        event.deliver(amount: 0.6, phase: .changed)
        fixture.handler.cancel()
        fixture.handler.cancel()
        XCTAssertEqual(cancelledAt, [0.6])
        XCTAssertEqual(progress, 0)
        XCTAssertTrue(event.deliver(amount: 1, complete: true))
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, phase: .changed, x: 100)))
    }

    func testInitialVerticalDriftDoesNotPermanentlyRejectLaterHorizontalIntent() {
        let fixture = SwipeFixture()
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, phase: .began, x: 0.25, y: 2.5)))
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, phase: .changed, y: 1)))
        XCTAssertEqual(fixture.started, 0, "Vertical samples must remain available for ordinary scrolling")
        let horizontal = GestureEvent(.scrollWheel, phase: .changed, x: 1)
        XCTAssertTrue(fixture.handler.handle(horizontal))
        XCTAssertEqual(horizontal.trackingCalls, 1)
        XCTAssertEqual(fixture.started, 1)
        fixture.handler.cancel()
    }

    func testDisabledSystemSwipeLegacyWheelMomentumAndModifiedScrollingNeverStartTracking() {
        let fixture = SwipeFixture()
        fixture.systemSwipeEnabled = false
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, phase: .began, x: 20)))
        fixture.systemSwipeEnabled = true
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, phase: .began, x: 20, precise: false)))
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, momentum: .began, x: 20)))
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, phase: .began, x: 20, modifiers: .option)))
        XCTAssertEqual(fixture.started, 0)
    }

    func testBecomingUnavailableCancelsNativeTrackingAndAllowsANewSequenceAfterReenabling() {
        let fixture = SwipeFixture()
        var enabled = true
        var count = 0
        fixture.handler.isEnabled = { enabled }
        fixture.handler.onSwipe = { count += 1 }
        let first = GestureEvent(.scrollWheel, phase: .began, x: 1)
        XCTAssertTrue(fixture.handler.handle(first))
        first.deliver(amount: 0.2, phase: .changed)
        enabled = false
        XCTAssertTrue(first.deliver(amount: 0.5, phase: .changed))
        XCTAssertEqual(count, 0)
        enabled = true
        let second = GestureEvent(.scrollWheel, phase: .began, x: 1)
        XCTAssertTrue(fixture.handler.handle(second))
        second.deliver(amount: 1, phase: .ended, complete: true)
        XCTAssertEqual(count, 1)
    }

    func testDiscreteSwipeUsesPhysicalDirectionAndInitialLocationWithoutScrollTrackingPreference() {
        for direction in [PanelGestureHandler.SwipeDirection.left, .right] {
            let fixture = SwipeFixture()
            fixture.systemSwipeEnabled = false
            fixture.handler.swipeDirection = { direction }
            var count = 0
            var isOverTarget = false
            fixture.handler.canBeginSwipe = { _ in isOverTarget }
            fixture.handler.onSwipe = { count += 1 }
            let delta = -direction.rawValue
            XCTAssertFalse(fixture.handler.handle(GestureEvent(.swipe, x: delta)))
            isOverTarget = true
            XCTAssertFalse(fixture.handler.handle(GestureEvent(.swipe, x: -delta)))
            XCTAssertFalse(fixture.handler.handle(GestureEvent(.swipe, phase: .cancelled, x: delta)))
            XCTAssertTrue(fixture.handler.handle(GestureEvent(.swipe, x: delta)))
            XCTAssertEqual(count, 1)
        }
    }

    func testOpeningSwipeMustStartOnItsTargetAndCanFinishAfterThePointerLeavesIt() {
        let fixture = SwipeFixture()
        fixture.handler.swipeDirection = { .left }
        var isOverTarget = false
        var count = 0
        fixture.handler.canBeginSwipe = { _ in isOverTarget }
        fixture.handler.onSwipe = { count += 1 }
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, phase: .began, x: -1)))
        isOverTarget = true
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, phase: .changed, x: -1)))
        let event = GestureEvent(.scrollWheel, phase: .began, x: -1)
        XCTAssertTrue(fixture.handler.handle(event))
        isOverTarget = false
        event.deliver(amount: -1, phase: .ended, complete: true)
        XCTAssertEqual(count, 1)
    }

    func testNonfiniteWheelAndNativeAmountsDoNotPoisonTheNextValidSample() {
        let fixture = SwipeFixture()
        var progress: CGFloat = 0
        fixture.handler.onSwipeProgress = { progress = $0 }
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, phase: .began, x: .nan)))
        let event = GestureEvent(.scrollWheel, phase: .changed, x: 1)
        XCTAssertTrue(fixture.handler.handle(event))
        event.deliver(amount: 0.2, phase: .changed)
        event.deliver(amount: .nan, phase: .changed)
        XCTAssertEqual(progress, 0.2, accuracy: 0.0001)
        event.deliver(amount: .infinity, phase: .changed)
        XCTAssertEqual(progress, 0.2, accuracy: 0.0001)
        event.deliver(amount: 0.4, phase: .changed)
        XCTAssertEqual(progress, 0.4, accuracy: 0.0001)
        fixture.handler.cancel()
    }

    func testOnlyOwnedHorizontalSequenceConsumesMomentumWithoutAdditionalProgressOrNavigation() {
        let fixture = SwipeFixture()
        var committed = 0
        var updates: [CGFloat] = []
        fixture.handler.onSwipe = { committed += 1 }
        fixture.handler.onSwipeProgress = { updates.append($0) }
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, momentum: .changed, x: 80)))
        let event = GestureEvent(.scrollWheel, phase: .began, x: 1)
        XCTAssertTrue(fixture.handler.handle(event))
        event.deliver(amount: 1, phase: .ended, complete: true)
        let updateCount = updates.count
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.scrollWheel, momentum: .began, x: 80)))
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.scrollWheel, momentum: .changed, x: 80)))
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.scrollWheel, momentum: .ended)))
        XCTAssertEqual(updates.count, updateCount)
        XCTAssertEqual(committed, 1)
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, phase: .began, x: 1, y: 20)))
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, momentum: .changed, y: 20)))
    }

    func testOwnedMomentumSurvivesNavigationReentrancyModifiersAndTemporaryUnavailability() {
        let fixture = SwipeFixture()
        var enabled = true
        var committed = 0
        fixture.handler.isEnabled = { enabled }
        fixture.handler.onSwipe = {
            committed += 1
            fixture.handler.cancel()
        }
        let event = GestureEvent(.scrollWheel, phase: .began, x: 1)
        XCTAssertTrue(fixture.handler.handle(event))
        event.deliver(amount: 1, phase: .ended, complete: true)
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.scrollWheel, momentum: .began, x: 40)))
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.scrollWheel, momentum: .changed, x: 40, modifiers: .option)))
        enabled = false
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.scrollWheel, momentum: .changed, x: 40)))
        enabled = true
        XCTAssertEqual(committed, 1)
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, phase: .began, x: 1, y: 20)))
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.scrollWheel, momentum: .changed, y: 20)))
    }

    func testModifierCancelsFluidSwipeBeforeItCanNavigate() {
        let fixture = SwipeFixture()
        var count = 0
        var progress: CGFloat = 0
        fixture.handler.onSwipe = { count += 1 }
        fixture.handler.onSwipeProgress = { progress = $0 }
        let event = GestureEvent(.scrollWheel, phase: .began, x: 1)
        XCTAssertTrue(fixture.handler.handle(event))
        event.deliver(amount: 0.6, phase: .changed)
        XCTAssertEqual(progress, 0.6)
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.flagsChanged, modifiers: .option)))
        XCTAssertEqual(progress, 0)
        XCTAssertTrue(event.deliver(amount: 1, phase: .ended, complete: true))
        XCTAssertEqual(count, 0)
    }

    func testPinchUsesStartingLocationAndReportsAccumulatedAmountsWithItsCompletion() {
        let fixture = SwipeFixture()
        let callbacks = PinchCallbacks(handler: fixture.handler)
        var isOverTarget = false
        fixture.handler.canMagnify = { _ in isOverTarget }
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.magnify, phase: .began, magnification: 0.1)))
        XCTAssertEqual(callbacks.began, 0)
        XCTAssertTrue(callbacks.deltas.isEmpty)
        XCTAssertTrue(callbacks.ended.isEmpty)
        isOverTarget = true
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, phase: .began, magnification: 0.1)))
        isOverTarget = false
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, phase: .changed, magnification: 0.1)))
        XCTAssertEqual(callbacks.amount, 0.2, accuracy: 0.0001)
        XCTAssertEqual(callbacks.began, 1)
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, phase: .ended, magnification: 0.05)))
        XCTAssertEqual(callbacks.ended, [false])
        XCTAssertEqual(callbacks.endedAmounts[0], 0.25, accuracy: 0.0001)

        isOverTarget = true
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, phase: .began, magnification: 0.25)))
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, phase: .changed, magnification: -0.1)))
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, phase: .cancelled, magnification: 10)))
        XCTAssertEqual(callbacks.began, 2)
        XCTAssertEqual(callbacks.deltas, [0.1, 0.1, 0.05, 0.25, -0.1],
                       "The cancelled terminal sample must not advance the consumer before restoration")
        XCTAssertEqual(callbacks.ended, [false, true])
        XCTAssertEqual(callbacks.endedAmounts[1], 0.15, accuracy: 0.0001)
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.endGesture)))
        XCTAssertEqual(callbacks.ended, [false, true], "Cancellation must request restoration only once")
    }

    func testUnavailablePanelCancelsPinchAndOnlyFiniteDeltasReachItsConsumer() {
        let fixture = SwipeFixture()
        let callbacks = PinchCallbacks(handler: fixture.handler)
        var enabled = true
        fixture.handler.isEnabled = { enabled }
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, phase: .began, magnification: 0.25)))
        for invalid in [CGFloat.nan, .infinity, -.infinity] {
            XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, phase: .changed, magnification: invalid)))
        }
        XCTAssertEqual(callbacks.deltas, [0.25])
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, phase: .changed, magnification: -0.1)))
        XCTAssertEqual(callbacks.amount, 0.15, accuracy: 0.0001)
        enabled = false
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.magnify, phase: .changed, magnification: 0.25)))
        XCTAssertEqual(callbacks.ended, [true])
        XCTAssertEqual(callbacks.endedAmounts[0], 0.15, accuracy: 0.0001)
        enabled = true
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.magnify, phase: .changed, magnification: 0.25)))
        XCTAssertEqual(callbacks.began, 1)
        XCTAssertEqual(callbacks.deltas, [0.25, -0.1])
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, phase: .began, magnification: 0.5)))
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.endGesture)))
        XCTAssertEqual(callbacks.began, 2)
        XCTAssertEqual(callbacks.ended, [true, false])
        XCTAssertEqual(callbacks.endedAmounts[1], 0.5)
    }

    func testRejectedPinchCannotStartWhenPointerEntersItsTargetDuringTheSameGesture() {
        for usesPhases in [true, false] {
            let fixture = SwipeFixture()
            let callbacks = PinchCallbacks(handler: fixture.handler)
            var overTarget = false
            fixture.handler.canMagnify = { _ in overTarget }
            _ = fixture.handler.handle(GestureEvent(.beginGesture))
            XCTAssertFalse(fixture.handler.handle(GestureEvent(.magnify, phase: usesPhases ? .began : [],
                                                               magnification: 0.1)))
            overTarget = true
            XCTAssertFalse(fixture.handler.handle(GestureEvent(.magnify, phase: usesPhases ? .changed : [],
                                                               magnification: 0.1)))
            XCTAssertEqual(callbacks.began, 0)
            XCTAssertTrue(callbacks.deltas.isEmpty)
            XCTAssertTrue(callbacks.ended.isEmpty)
            XCTAssertFalse(fixture.handler.handle(GestureEvent(.endGesture)))
            XCTAssertTrue(callbacks.ended.isEmpty)

            _ = fixture.handler.handle(GestureEvent(.beginGesture))
            XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, phase: usesPhases ? .began : [],
                                                              magnification: 0.1)))
            XCTAssertEqual(callbacks.began, 1)
            XCTAssertEqual(callbacks.deltas, [0.1])
            XCTAssertTrue(fixture.handler.handle(GestureEvent(.endGesture)))
            XCTAssertEqual(callbacks.ended, [false])
        }
    }

    func testCancelledPhaselessPinchCannotResumeAfterModifierRelease() {
        let fixture = SwipeFixture()
        var began = 0
        var deltas: [CGFloat] = []
        var ended: [Bool] = []
        fixture.handler.onMagnificationBegan = { began += 1 }
        fixture.handler.onMagnify = { deltas.append($0) }
        fixture.handler.onMagnificationEnded = { ended.append($0) }
        _ = fixture.handler.handle(GestureEvent(.beginGesture))
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, magnification: 0.25)))
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.flagsChanged, modifiers: .option)))
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.magnify, magnification: 0.1)))
        XCTAssertEqual(began, 1)
        XCTAssertEqual(deltas, [0.25])
        XCTAssertEqual(ended, [true])
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.endGesture, modifiers: .option)))

        _ = fixture.handler.handle(GestureEvent(.beginGesture))
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, magnification: 0.1)))
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.endGesture)))
        XCTAssertEqual(began, 2)
        XCTAssertEqual(deltas, [0.25, 0.1])
        XCTAssertEqual(ended, [true, false])
    }

    func testPinchTerminalEventClearsRejectionWhilePanelIsUnavailable() {
        let fixture = SwipeFixture()
        var enabled = true
        var ended: [Bool] = []
        fixture.handler.isEnabled = { enabled }
        fixture.handler.onMagnificationEnded = { ended.append($0) }
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, magnification: 0.1)))
        enabled = false
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.magnify, phase: .changed, magnification: 0.1)))
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.magnify, phase: .ended)))
        enabled = true
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, magnification: 0.1)))
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.endGesture)))
        XCTAssertEqual(ended, [true, false])
    }

    func testCommandModifierCancelsPinchAndBlocksItsRemainderUntilANewBoundary() {
        let fixture = SwipeFixture()
        let callbacks = PinchCallbacks(handler: fixture.handler)
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.magnify, phase: .began, magnification: 0.1,
                                                           modifiers: .command)))
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.magnify, phase: .changed, magnification: 0.1)))
        XCTAssertEqual(callbacks.began, 0)
        XCTAssertTrue(callbacks.deltas.isEmpty)
        XCTAssertTrue(callbacks.ended.isEmpty)
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, phase: .began, magnification: 0.25)))
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.flagsChanged, modifiers: .command)))
        XCTAssertEqual(callbacks.ended, [true])
        XCTAssertEqual(callbacks.endedAmounts, [0.25])
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.keyDown, modifiers: .command)))
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.flagsChanged)))
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.magnify, phase: .changed, magnification: 0.1)))
        XCTAssertEqual(callbacks.deltas, [0.25])
        XCTAssertEqual(callbacks.began, 1)
        XCTAssertFalse(fixture.handler.handle(GestureEvent(.magnify, phase: .ended, modifiers: .command)))
        XCTAssertEqual(callbacks.ended, [true])
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.magnify, phase: .began, magnification: -0.2)))
        XCTAssertTrue(fixture.handler.handle(GestureEvent(.endGesture)))
        XCTAssertEqual(callbacks.began, 2)
        XCTAssertEqual(callbacks.deltas, [0.25, -0.2])
        XCTAssertEqual(callbacks.ended, [true, false])
        XCTAssertEqual(callbacks.endedAmounts, [0.25, -0.2])
    }

}

@MainActor
private final class PinchCallbacks {
    private(set) var began = 0
    private(set) var amount: CGFloat = 0
    private(set) var deltas: [CGFloat] = []
    private(set) var ended: [Bool] = []
    private(set) var endedAmounts: [CGFloat] = []

    init(handler: PanelGestureHandler) {
        handler.onMagnificationBegan = { [unowned self] in
            began += 1
            amount = 0
        }
        handler.onMagnify = { [unowned self] delta in
            deltas.append(delta)
            amount += delta
        }
        handler.onMagnificationEnded = { [unowned self] cancelled in
            ended.append(cancelled)
            endedAmounts.append(amount)
        }
    }
}

@MainActor
private final class SwipeFixture {
    var systemSwipeEnabled = true
    var started = 0
    lazy var handler: PanelGestureHandler = {
        let handler = PanelGestureHandler(isSwipeNavigationEnabled: { [unowned self] in systemSwipeEnabled })
        handler.onSwipeBegan = { [unowned self] in
            started += 1
            return true
        }
        return handler
    }()
}

private final class GestureEvent: NSEvent {
    typealias TrackingCallback = (CGFloat, NSEvent.Phase, Bool, UnsafeMutablePointer<ObjCBool>) -> Void

    private let eventType: NSEvent.EventType
    private let eventPhase: NSEvent.Phase
    private let eventMomentum: NSEvent.Phase
    private let x: CGFloat
    private let y: CGFloat
    private let amount: CGFloat
    private let precise: Bool
    private let inverted: Bool
    private let modifiers: NSEvent.ModifierFlags
    private var callback: TrackingCallback?
    private(set) var trackingCalls = 0

    init(_ type: NSEvent.EventType, phase: NSEvent.Phase = [], momentum: NSEvent.Phase = [],
         x: CGFloat = 0, y: CGFloat = 0, magnification: CGFloat = 0, precise: Bool = true,
         modifiers: NSEvent.ModifierFlags = [], inverted: Bool = true) {
        eventType = type
        eventPhase = phase
        eventMomentum = momentum
        self.x = x
        self.y = y
        amount = magnification
        self.precise = precise
        self.inverted = inverted
        self.modifiers = modifiers
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var type: NSEvent.EventType { eventType }
    override var phase: NSEvent.Phase { eventPhase }
    override var momentumPhase: NSEvent.Phase { eventMomentum }
    override var deltaX: CGFloat { x }
    override var deltaY: CGFloat { y }
    override var scrollingDeltaX: CGFloat { x }
    override var scrollingDeltaY: CGFloat { y }
    override var magnification: CGFloat { amount }
    override var hasPreciseScrollingDeltas: Bool { precise }
    override var isDirectionInvertedFromDevice: Bool { inverted }
    override var modifierFlags: NSEvent.ModifierFlags { modifiers }

    override func trackSwipeEvent(options: NSEvent.SwipeTrackingOptions = [],
                                  dampenAmountThresholdMin minDampenThreshold: CGFloat,
                                  max maxDampenThreshold: CGFloat,
                                  usingHandler trackingHandler: @escaping TrackingCallback) {
        trackingCalls += 1
        callback = trackingHandler
    }

    @discardableResult
    func deliver(amount: CGFloat, phase: NSEvent.Phase = [], complete: Bool = false) -> Bool {
        guard let callback else { return false }
        var stop = ObjCBool(false)
        callback(amount, phase, complete, &stop)
        return stop.boolValue
    }
}
