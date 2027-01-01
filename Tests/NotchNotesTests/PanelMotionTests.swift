import AppKit
import XCTest
@testable import NotchNotes

@MainActor
final class PanelMotionTests: XCTestCase {
    func testMotionProfilesKeepBounceSubtleAndSettleAtExactEndpoints() {
        let profiles: [(String, MotionProfile)] = [
            ("opening", .opening), ("closing", .closing),
            ("enlargement", .enlargement), ("restoration", .restoration),
            ("resizing", .resizing), ("hover", .hover)
        ]

        for (name, profile) in profiles {
            XCTAssertEqual(profile.value(at: 0), 0, name)
            XCTAssertEqual(profile.value(at: profile.duration), 1, name)
            XCTAssertEqual(profile.value(at: profile.duration * 2), 1, name)
            var previous: CGFloat = 0
            var peak: CGFloat = 0
            for sample in 0..<200 {
                let elapsed = profile.duration * Double(sample) / 199
                let value = profile.value(at: elapsed)
                XCTAssertTrue(value.isFinite, name)
                XCTAssertGreaterThanOrEqual(value, 0, name)
                XCTAssertLessThanOrEqual(value, profile.allowsOvershoot ? 1.02 : 1, name)
                if !profile.allowsOvershoot { XCTAssertGreaterThanOrEqual(value, previous, name) }
                peak = max(peak, value)
                previous = value
            }

            if profile.allowsOvershoot {
                XCTAssertGreaterThan(peak, 1.005, "\(name) should have a small real spring overshoot")
                XCTAssertGreaterThan(peak, profile.value(at: profile.duration * 0.9),
                                     "\(name) should return from its peak before completion")
            }

            XCTAssertGreaterThan(profile.value(at: profile.duration * 0.8), 0.9,
                                 "\(name) should reach its destination promptly")
            let penultimate = profile.value(at: profile.duration * 0.99)
            if !profile.allowsOvershoot {
                XCTAssertLessThan(penultimate, 1, "\(name) should settle rather than finish early")
            }
            XCTAssertLessThan(abs(1 - penultimate), 0.01,
                              "\(name) should not jump visibly at completion")
        }
    }

    func testRemainingPathDurationsStayBoundedAndRejectInvalidFractions() {
        for profile in [MotionProfile.opening, .closing, .enlargement, .restoration, .resizing, .hover] {
            for fraction: CGFloat in [0.0001, 0.01, 0.1, 0.5, 0.9, 1, 2] {
                let shortened = profile.remaining(fraction)
                XCTAssertTrue(shortened.duration.isFinite)
                XCTAssertGreaterThanOrEqual(shortened.duration, min(0.06, profile.duration))
                XCTAssertLessThanOrEqual(shortened.duration, profile.duration)
                XCTAssertEqual(shortened.allowsOvershoot, profile.allowsOvershoot)
            }
            XCTAssertLessThan(profile.remaining(0.1).duration, profile.duration)
            XCTAssertEqual(profile.remaining(1).duration, profile.duration)
            for invalid: CGFloat in [0, -1, .nan, .infinity, -.infinity] {
                let shortened = profile.remaining(invalid)
                XCTAssertEqual(shortened.duration, 0)
                XCTAssertEqual(shortened.value(at: 0), 1)
            }
        }
    }

    func testSwipeSettlementsRemainBriefAndSkipCompletedOrInvalidPaths() {
        for remaining: CGFloat in [0.0001, 0.1, 0.5, 1, 2] {
            let profile = MotionProfile.swipeSettlement(remainingProgress: remaining)
            XCTAssertTrue(profile.duration.isFinite)
            XCTAssertGreaterThanOrEqual(profile.duration, 0.025)
            XCTAssertLessThanOrEqual(profile.duration, 0.08)
            XCTAssertFalse(profile.allowsOvershoot, "Page settlements must stay inside their physical progress")
            XCTAssertEqual(profile.value(at: profile.duration), 1)
        }
        for remaining: CGFloat in [0, -1, .nan, .infinity, -.infinity] {
            let profile = MotionProfile.swipeSettlement(remainingProgress: remaining)
            XCTAssertEqual(profile.duration, 0)
            XCTAssertEqual(profile.value(at: 0), 1)
        }
    }

    func testCancellingInsideATimerUpdateSuppressesFurtherUpdatesAndCompletion() {
        var motion: PanelMotion?
        var values: [CGFloat] = []
        var cancelledAtUpdateCount: Int?
        var completionCount = 0
        defer { motion?.cancel(); motion = nil }

        motion = PanelMotion.animate(profile: MotionProfile(duration: 0.06), update: { value in
            values.append(value)
            if value > 0, cancelledAtUpdateCount == nil {
                motion?.cancel()
                cancelledAtUpdateCount = values.count
            }
        }, completion: {
            completionCount += 1
        })

        XCTAssertEqual(values, [0], "The initial frame should be synchronous")
        runMainRunLoop(until: { cancelledAtUpdateCount != nil })
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.09))

        XCTAssertEqual(values.count, cancelledAtUpdateCount)
        XCTAssertEqual(completionCount, 0)
    }

    func testReplacingAMotionInsideItsUpdateOnlyCompletesTheReplacement() {
        var original: PanelMotion?
        var replacement: PanelMotion?
        var originalValues: [CGFloat] = []
        var replacementValues: [CGFloat] = []
        var originalCountAtReplacement: Int?
        var originalCompletions = 0
        var replacementCompletions = 0
        defer {
            original?.cancel()
            replacement?.cancel()
            original = nil
            replacement = nil
        }

        original = PanelMotion.animate(profile: MotionProfile(duration: 0.06), update: { value in
            originalValues.append(value)
            guard value > 0, replacement == nil else { return }
            original?.cancel()
            originalCountAtReplacement = originalValues.count
            replacement = PanelMotion.animate(profile: MotionProfile(duration: 0.05), update: {
                replacementValues.append($0)
            }, completion: {
                replacementCompletions += 1
            })
        }, completion: {
            originalCompletions += 1
        })

        runMainRunLoop(until: { replacementCompletions > 0 })
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.09))

        XCTAssertEqual(originalValues.count, originalCountAtReplacement)
        XCTAssertEqual(originalCompletions, 0)
        XCTAssertEqual(replacementValues.first, 0)
        XCTAssertEqual(replacementValues.last, 1)
        XCTAssertEqual(replacementCompletions, 1)
    }

    func testZeroAndInvalidDurationsSynchronouslyDeliverOneFiniteEndpoint() {
        for duration: TimeInterval in [0, -1, .nan, .infinity, -.infinity] {
            let profile = MotionProfile(duration: duration)
            var values: [CGFloat] = []
            var calls: [String] = []
            let motion = PanelMotion.animate(profile: profile, update: {
                values.append($0)
                calls.append("update")
            }, completion: {
                calls.append("completion")
            })

            XCTAssertTrue(profile.duration.isFinite)
            XCTAssertEqual(profile.duration, 0)
            XCTAssertEqual(values, [1])
            XCTAssertTrue(values.allSatisfy(\.isFinite))
            XCTAssertEqual(calls, ["update", "completion"])
            motion.cancel()
            XCTAssertEqual(calls, ["update", "completion"])
        }
    }

    private func runMainRunLoop(until condition: () -> Bool, timeout: TimeInterval = 0.5,
                                file: StaticString = #filePath, line: UInt = #line) {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while !condition(), ProcessInfo.processInfo.systemUptime < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002))
        }
        XCTAssertTrue(condition(), "Timed out waiting for the animation callback", file: file, line: line)
    }
}
