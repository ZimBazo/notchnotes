import AppKit

@MainActor
final class PanelHaptics {
    enum ResizeBoundary: Hashable {
        case minimumWidth, maximumWidth
        case minimumHeight, maximumHeight
        case standardWidth, standardHeight
    }

    private let preferences: ToolbarPreferences
    private let performAlignment: () -> Void
    private let performTransition: () -> Void
    private var resizeBoundaries: Set<ResizeBoundary> = []

    init(preferences: ToolbarPreferences,
         performAlignment: @escaping () -> Void = {
             NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
         },
         performTransition: @escaping () -> Void = {
             NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
         }) {
        self.preferences = preferences
        self.performAlignment = performAlignment
        self.performTransition = performTransition
    }

    func alignment() {
        guard preferences.usesHapticFeedback else { return }
        performAlignment()
    }

    func transition() {
        guard preferences.usesHapticFeedback else { return }
        performTransition()
    }

    func updateResizeBoundaries(_ boundaries: Set<ResizeBoundary>) {
        let enteredBoundary = !boundaries.subtracting(resizeBoundaries).isEmpty
        resizeBoundaries = boundaries
        if enteredBoundary { alignment() }
    }

    func resetResize(boundaries: Set<ResizeBoundary> = []) {
        resizeBoundaries = boundaries
    }
}
