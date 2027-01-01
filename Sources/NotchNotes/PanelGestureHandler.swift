import AppKit

@MainActor
final class PanelGestureHandler {
    enum SwipeDirection: CGFloat { case left = -1, right = 1 }
    typealias SwipeTrackingHandler = (CGFloat, NSEvent.Phase, Bool, UnsafeMutablePointer<ObjCBool>) -> Void
    typealias SwipeTracker = (NSEvent, NSEvent.SwipeTrackingOptions, CGFloat, CGFloat, @escaping SwipeTrackingHandler) -> Void

    var isEnabled: () -> Bool = { true }
    var canBeginSwipe: (NSEvent) -> Bool = { _ in true }
    var swipeDirection: () -> SwipeDirection = { .right }
    var canSwipe: ((SwipeDirection) -> Bool)?
    private(set) var activeSwipeDirection: SwipeDirection?
    var canMagnify: (NSEvent) -> Bool = { _ in true }
    var onSwipeBegan: () -> Bool = { true }
    var onSwipe: () -> Void = {}
    var onSwipeCancelled: () -> Void = {}
    var onMagnificationBegan: () -> Void = {}
    var onMagnify: (CGFloat) -> Void = { _ in }
    var onMagnificationEnded: (Bool) -> Void = { _ in }
    var onSwipeProgress: (CGFloat) -> Void = { _ in }

    private enum ScrollAxis { case undecided, ignored, tracking, finished }
    private enum Magnification { case idle, tracking, ignored }
    private let isSwipeNavigationEnabled: () -> Bool
    private let trackSwipe: SwipeTracker
    private var scrollAxis = ScrollAxis.undecided
    private var scrollOriginAccepted: Bool?
    private var awaitingScrollBegan = false
    private var ownsScrollSequence = false
    private var swipeID: UUID?
    private var releasedSwipeTarget: CGFloat?
    private var swipeSettlement: PanelMotion?
    private var magnification = Magnification.idle

    init(isSwipeNavigationEnabled: @escaping () -> Bool = { NSEvent.isSwipeTrackingFromScrollEventsEnabled },
         trackSwipe: @escaping SwipeTracker = { event, options, minimum, maximum, callback in
             event.trackSwipeEvent(options: options, dampenAmountThresholdMin: minimum,
                                   max: maximum, usingHandler: callback)
         }) {
        self.isSwipeNavigationEnabled = isSwipeNavigationEnabled
        self.trackSwipe = trackSwipe
    }

    func handle(_ event: NSEvent) -> Bool {
        let startsMagnification = event.type == .beginGesture
            || (event.type == .magnify && event.phase.contains(.began))
        let endsMagnification = event.type == .endGesture
            || (event.type == .magnify && !event.phase.intersection([.ended, .cancelled]).isEmpty)
        if startsMagnification {
            let wasTracking = magnification == .tracking
            magnification = .idle
            if wasTracking { onMagnificationEnded(true) }
        }
        guard isEnabled(), event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
            let consumesOwnedMomentum = event.type == .scrollWheel
                && !event.momentumPhase.isEmpty && ownsScrollSequence
            cancel()
            if event.type == .magnify || event.type == .beginGesture { magnification = .ignored }
            // Gesture boundaries still arrive while modifiers or another interaction disable input.
            if endsMagnification { magnification = .idle }
            return consumesOwnedMomentum
        }
        switch event.type {
        case .magnify:
            return magnify(with: event)
        case .endGesture:
            let wasTracking = magnification == .tracking
            magnification = .idle
            if wasTracking { onMagnificationEnded(false) }
            return wasTracking
        case .scrollWheel:
            return scroll(with: event)
        case .swipe:
            finishReleasedSwipe()
            guard swipeID == nil, !event.phase.contains(.cancelled),
                  canBeginSwipe(event),
                  abs(event.deltaX) > abs(event.deltaY) else { return false }
            // Discrete swipe events use +1 for left and -1 for right, independent of scrolling preferences.
            let direction: SwipeDirection = event.deltaX > 0 ? .left : .right
            guard allowsSwipe(direction) else { return false }
            activeSwipeDirection = direction
            onSwipe()
            activeSwipeDirection = nil
            return true
        default:
            return false
        }
    }

    func cancel() {
        let hadTrackedSwipe = swipeID != nil
        swipeID = nil
        releasedSwipeTarget = nil
        swipeSettlement?.cancel()
        swipeSettlement = nil
        scrollAxis = .finished
        scrollOriginAccepted = nil
        awaitingScrollBegan = false
        if hadTrackedSwipe {
            onSwipeCancelled()
            onSwipeProgress(0)
        }
        activeSwipeDirection = nil
        if magnification == .tracking {
            magnification = .ignored
            onMagnificationEnded(true)
        }
    }

    private func magnify(with event: NSEvent) -> Bool {
        let isTerminal = !event.phase.intersection([.ended, .cancelled]).isEmpty
        if magnification == .ignored {
            if isTerminal { magnification = .idle }
            return false
        }
        if magnification == .idle {
            guard !isTerminal else { return false }
            guard canMagnify(event) else {
                magnification = .ignored
                return false
            }
            magnification = .tracking
            onMagnificationBegan()
        }
        if event.phase.contains(.cancelled) {
            magnification = .idle
            onMagnificationEnded(true)
        } else {
            if event.magnification.isFinite { onMagnify(event.magnification) }
            if event.phase.contains(.ended) {
                magnification = .idle
                onMagnificationEnded(false)
            }
        }
        return true
    }

    private func scroll(with event: NSEvent) -> Bool {
        guard event.momentumPhase.isEmpty else { return ownsScrollSequence }
        if !event.phase.intersection([.mayBegin, .began]).isEmpty { finishReleasedSwipe() }
        if event.phase.contains(.mayBegin) {
            guard swipeID == nil else { return true }
            if !awaitingScrollBegan { prepareScroll(with: event) }
            awaitingScrollBegan = true
        } else if event.phase.contains(.began) {
            guard swipeID == nil else { return true }
            if !awaitingScrollBegan { prepareScroll(with: event) }
            awaitingScrollBegan = false
        }
        // AppKit owns physical tracking; the short settlement owns progress
        // after release. Raw wheel events must not advance either one.
        if swipeID != nil { return true }
        if !event.phase.intersection([.ended, .cancelled]).isEmpty {
            scrollAxis = .finished
            scrollOriginAccepted = nil
            awaitingScrollBegan = false
            return false
        }
        guard scrollAxis == .undecided,
              isSwipeNavigationEnabled(), event.hasPreciseScrollingDeltas,
              event.scrollingDeltaX.isFinite, event.scrollingDeltaY.isFinite,
              event.phase.contains(.began) || event.phase.contains(.changed) else { return false }
        if scrollOriginAccepted == nil { scrollOriginAccepted = canBeginSwipe(event) }
        guard scrollOriginAccepted == true else {
            scrollAxis = .ignored
            return false
        }
        // Leave vertical scrolling to the target view. Do not latch a rejection
        // from the small, often diagonal sample preceding a horizontal swipe.
        guard abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return false }
        // Normalize the content-scrolling preference to physical finger direction.
        let scrollingSign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        let direction: SwipeDirection = event.scrollingDeltaX * scrollingSign > 0 ? .right : .left
        guard allowsSwipe(direction) else { return false }
        activeSwipeDirection = direction
        guard onSwipeBegan() else {
            activeSwipeDirection = nil
            scrollAxis = .ignored
            return false
        }
        // Consumers may clear old interactions while preparing a panel pull.
        activeSwipeDirection = direction

        let id = UUID()
        swipeID = id
        releasedSwipeTarget = nil
        scrollAxis = .tracking
        ownsScrollSequence = true
        let amountSign = direction.rawValue * scrollingSign
        trackSwipe(event, [.lockDirection, .clampGestureAmount], amountSign < 0 ? -1 : 0,
                   amountSign > 0 ? 1 : 0) { [weak self] amount, phase, isComplete, stop in
            guard let self, self.swipeID == id, self.releasedSwipeTarget == nil else {
                stop.pointee = true
                return
            }
            guard self.isEnabled() else {
                self.cancel()
                stop.pointee = true
                return
            }
            guard amount.isFinite else {
                if isComplete || !phase.intersection([.ended, .cancelled]).isEmpty {
                    self.cancel()
                    stop.pointee = true
                }
                return
            }
            let progress = min(1, max(0, amount * amountSign))
            self.onSwipeProgress(progress)
            // Progress can synchronously trigger a command that cancels tracking.
            guard self.swipeID == id else { stop.pointee = true; return }
            if !phase.intersection([.ended, .cancelled]).isEmpty {
                // AppKit has already decided the outcome. Stop its post-release
                // animation and settle from this exact frame on our own clock.
                stop.pointee = true
                self.settleSwipe(id: id, from: progress, target: phase.contains(.cancelled) ? 0 : 1)
            } else if isComplete {
                stop.pointee = true
                self.finishSwipe(id: id, target: progress == 1 ? 1 : 0)
            }
        }
        return true
    }

    private func settleSwipe(id: UUID, from progress: CGFloat, target: CGFloat) {
        releasedSwipeTarget = target
        guard progress != target else {
            finishSwipe(id: id, target: target)
            return
        }
        let profile = MotionProfile.swipeSettlement(remainingProgress: abs(target - progress))
        let settlement = PanelMotion.animate(profile: profile, update: { [weak self] amount in
            guard let self, self.swipeID == id else { return }
            guard self.isEnabled() else { self.cancel(); return }
            self.onSwipeProgress(progress + (target - progress) * amount)
        }, completion: { [weak self] in
            self?.finishSwipe(id: id, target: target)
        })
        // The initial update is synchronous and may cancel this interaction.
        if swipeID == id { swipeSettlement = settlement }
        else { settlement.cancel() }
    }

    private func finishReleasedSwipe() {
        guard let id = swipeID, let target = releasedSwipeTarget else { return }
        finishSwipe(id: id, target: target)
    }

    private func finishSwipe(id: UUID, target: CGFloat) {
        guard swipeID == id else { return }
        swipeID = nil
        releasedSwipeTarget = nil
        swipeSettlement?.cancel()
        swipeSettlement = nil
        scrollAxis = .finished
        scrollOriginAccepted = nil
        awaitingScrollBegan = false
        onSwipeProgress(target)
        if target == 1 { onSwipe() }
        else { onSwipeCancelled() }
        onSwipeProgress(0)
        activeSwipeDirection = nil
    }

    private func prepareScroll(with event: NSEvent) {
        ownsScrollSequence = false
        let accepted = canBeginSwipe(event)
        scrollOriginAccepted = accepted
        scrollAxis = accepted ? .undecided : .ignored
    }

    private func allowsSwipe(_ direction: SwipeDirection) -> Bool {
        canSwipe?(direction) ?? (direction == swipeDirection())
    }
}
