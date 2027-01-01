import AppKit

@MainActor
final class PanelMotion {
    private var timer: Timer?
    private let startedAt = ProcessInfo.processInfo.systemUptime
    private let duration: TimeInterval
    private let update: (CGFloat) -> Void
    private var completion: (() -> Void)?

    private init(duration: TimeInterval, update: @escaping (CGFloat) -> Void,
                 completion: @escaping () -> Void) {
        self.duration = duration
        self.update = update
        self.completion = completion
    }

    static func animate(duration: TimeInterval, update: @escaping (CGFloat) -> Void,
                        completion: @escaping () -> Void) -> PanelMotion {
        let motion = PanelMotion(duration: duration, update: update, completion: completion)
        guard duration > 0 else {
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
        timer?.invalidate()
        timer = nil
        completion = nil
    }

    private func tick() {
        let progress = min(1, (ProcessInfo.processInfo.systemUptime - startedAt) / duration)
        let remaining = 1 - progress
        update(CGFloat(1 - remaining * remaining * remaining))
        if progress >= 1 { finish() }
    }

    private func finish() {
        timer?.invalidate()
        timer = nil
        let completion = completion
        self.completion = nil
        completion?()
    }

    deinit { timer?.invalidate() }
}
