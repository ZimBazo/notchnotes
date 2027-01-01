import AppKit
import SwiftUI

/// Product timing built on Apple's spring model (macOS 14+).
/// Direct manipulation deliberately bypasses these automatic transitions.
struct MotionProfile {
    enum Curve { case spring, springy, hover }

    let duration: TimeInterval
    private let curve: Curve

    static let opening = Self(duration: 0.18, curve: .springy)
    static let closing = Self(duration: 0.13)
    static let enlargement = Self(duration: 0.23, curve: .springy)
    static let restoration = Self(duration: 0.18)
    static let resizing = Self(duration: 0.14, curve: .springy)
    static let hover = Self(duration: 0.08, curve: .hover)

    var allowsOvershoot: Bool {
        if case .springy = curve { return true }
        return false
    }

    init(duration: TimeInterval, curve: Curve = .spring) {
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.curve = curve
    }

    func remaining(_ fraction: CGFloat) -> Self {
        guard fraction.isFinite, fraction > 0 else { return Self(duration: 0, curve: curve) }
        // A short remaining path should finish sooner without becoming a hard snap.
        return Self(duration: min(duration, max(0.06, duration * sqrt(Double(min(1, fraction))))), curve: curve)
    }

    static func swipeSettlement(remainingProgress: CGFloat) -> Self {
        guard remainingProgress.isFinite, remainingProgress > 0 else { return Self(duration: 0) }
        return Self(duration: max(0.025, 0.08 * Double(min(1, remainingProgress))))
    }

    func value(at elapsed: TimeInterval) -> CGFloat {
        guard duration > 0 else { return 1 }
        guard !elapsed.isNaN, elapsed > 0 else { return 0 }
        guard elapsed < duration else { return 1 }
        let value: Double
        switch curve {
        case .spring, .springy:
            let spring = Spring(settlingDuration: duration, dampingRatio: allowsOvershoot ? 0.8 : 1,
                                epsilon: 0.001)
            let endpoint = spring.value(target: 1.0, time: duration)
            value = spring.value(target: 1.0, time: elapsed) / endpoint
        case .hover:
            value = UnitCurve.bezier(startControlPoint: .init(x: 0.20, y: 0),
                                     endControlPoint: .init(x: 0, y: 1))
                .value(at: elapsed / duration)
        }
        return CGFloat(min(allowsOvershoot ? 1.02 : 1, max(0, value)))
    }
}

@MainActor
final class PanelMotion {
    private var timer: Timer?
    private let startedAt = ProcessInfo.processInfo.systemUptime
    private let profile: MotionProfile
    private let update: (CGFloat) -> Void
    private var completion: (() -> Void)?
    private var isActive = true

    private init(profile: MotionProfile, update: @escaping (CGFloat) -> Void,
                 completion: @escaping () -> Void) {
        self.profile = profile
        self.update = update
        self.completion = completion
    }

    static func animate(profile: MotionProfile, update: @escaping (CGFloat) -> Void,
                        completion: @escaping () -> Void) -> PanelMotion {
        let motion = PanelMotion(profile: profile, update: update, completion: completion)
        guard profile.duration > 0 else {
            update(1)
            motion.finish()
            return motion
        }
        update(0)
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak motion] _ in
            MainActor.assumeIsolated { motion?.tick() }
        }
        timer.tolerance = 0.001
        motion.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        return motion
    }

    func cancel() {
        isActive = false
        timer?.invalidate()
        timer = nil
        completion = nil
    }

    private func tick() {
        guard isActive else { return }
        let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
        update(profile.value(at: elapsed))
        // Updating a window or a gesture can synchronously cancel this motion.
        if isActive, elapsed >= profile.duration { finish() }
    }

    private func finish() {
        guard isActive else { return }
        isActive = false
        timer?.invalidate()
        timer = nil
        let completion = completion
        self.completion = nil
        completion?()
    }

    deinit { timer?.invalidate() }
}
