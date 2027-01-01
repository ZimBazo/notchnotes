import AppKit
import Combine
import NotesCore
import NotesEditor
import SwiftUI

enum ScreenEdge: String, CaseIterable {
    case left
    case right
}

@MainActor
final class PanelController: NSObject, ObservableObject, NSWindowDelegate {
    @Published private(set) var isLargeWindow = false
    @Published private(set) var isChangingWindowMode = false
    @Published private(set) var isExpanded = false
    @Published var isPinned = false
    @Published private(set) var isPreviewingMarkdown = false
    @Published private(set) var isShowingMarkdownSource = false
    @Published private(set) var isShowingNotes = false
    @Published private(set) var edge: ScreenEdge
    @Published private(set) var shortcutError: String?
    @Published private(set) var focusRequest = UUID()
    @Published private(set) var contentSize = PanelGeometry.defaultSize
    let textPreferences: DocumentTextPreferences
    @Published private(set) var contentOpacity = 0.0
    @Published private(set) var isTransitioning = false
    @Published private(set) var isPullingPanel = false
    @Published private(set) var isSwipingToNotes = false
    @Published private(set) var isSwipingFromNotes = false
    private(set) var backGestureProgress: CGFloat = 0
    weak var swipeContentView: PanelSwipeContentView?

    private let store: NotesStore
    private let toolbarPreferences: ToolbarPreferences
    private let defaults: UserDefaults
    private let shouldReduceMotion: () -> Bool
    private let haptics: PanelHaptics
    private let gestureHandler: PanelGestureHandler
    private var windowModeAnimation: PanelMotion?
    private var finishWindowModeTransition: (() -> Void)?
    private var magnificationAmount: CGFloat?
    private enum SwipeNavigation { case panel, notes(showing: Bool), quickPreview }
    private var swipeNavigation: SwipeNavigation?
    private weak var swipeFirstResponder: NSResponder?
    private struct PanelPull {
        let startedExpanded: Bool
        let initialProgress: CGFloat
        let initialFrame: NSRect
        let collapsed: NSRect
        let expanded: NSRect
        let firstResponder: NSResponder?
        var progress: CGFloat
    }
    private var panelPull: PanelPull?
    private var resizeSnap: PanelResizeEdges = []
    private var hasResizeFeedbackBaseline = false
    private var panel: EdgePanel?
    private var resizeView: PanelResizeView?
    private var resizeStartFrame: NSRect?
    private var preferredSize: NSSize
    private var expandedCenterY: CGFloat?
    private var frameAnimation: PanelMotion?
    private var expansionFrames: (collapsed: NSRect, expanded: NSRect)?
    private var presentsPanel = false
    private var shortcut: GlobalShortcut?
    private var outsideClickMonitor: Any?
    private var escapeMonitor: Any?
    private var screenObserver: NSObjectProtocol?
    private var accessibilityObserver: NSObjectProtocol?
    private var attachedDisplayID: CGDirectDisplayID?
    private let edgePreferenceKey = "panel.screenEdge"
    private static let widthPreferenceKey = "panel.expandedWidth"
    private static let heightPreferenceKey = "panel.expandedHeight"

    init(store: NotesStore, toolbarPreferences: ToolbarPreferences, defaults: UserDefaults = .standard,
         textPreferences: DocumentTextPreferences? = nil,
         haptics: PanelHaptics? = nil,
         gestureHandler: PanelGestureHandler? = nil,
         shouldReduceMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }) {
        self.store = store
        self.toolbarPreferences = toolbarPreferences
        self.defaults = defaults
        self.textPreferences = textPreferences ?? DocumentTextPreferences(defaults: defaults)
        self.shouldReduceMotion = shouldReduceMotion
        self.haptics = haptics ?? PanelHaptics(preferences: toolbarPreferences)
        self.gestureHandler = gestureHandler ?? PanelGestureHandler()
        edge = ScreenEdge(rawValue: defaults.string(forKey: "panel.screenEdge") ?? "") ?? .right
        let width = defaults.double(forKey: Self.widthPreferenceKey)
        let height = defaults.double(forKey: Self.heightPreferenceKey)
        preferredSize = NSSize(width: width.isFinite && width > 0 ? width : PanelGeometry.defaultSize.width,
                               height: height.isFinite && height > 0 ? height : PanelGeometry.defaultSize.height)
        super.init()
    }

    var window: NSPanel? { panel }
    var showsCollapsedTab: Bool { !isExpanded && (!isTransitioning || isPullingPanel) }
    var isSwipingNotes: Bool { isSwipingToNotes || isSwipingFromNotes }
    var reducesMotion: Bool { shouldReduceMotion() }
    var canToggleLargeWindow: Bool {
        panel != nil && isExpanded && !isChangingWindowMode && !isTransitioning && !isPullingPanel && !isSwipingNotes
            && panel?.attachedSheet == nil && !isTrackingNoteContextMenu(in: panel?.contentView)
    }

    func start() {
        guard panel == nil, let screen = initialScreen else { return }
        preparePanel(on: screen)
        presentsPanel = true
        panel?.orderFrontRegardless()

        shortcut = GlobalShortcut { [weak self] in self?.toggle() }
        shortcutError = shortcut?.errorMessage

        installEventMonitors()
    }

    func preparePanel(on screen: NSScreen) {
        guard panel == nil else { return }
        attachedDisplayID = displayID(for: screen)
        contentSize = frame(on: screen, expanded: true).size

        let panel = EdgePanel(
            contentRect: frame(on: screen, expanded: false),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.title = "NotchNotes"
        panel.delegate = self
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.animationBehavior = .none
        panel.onEscape = { [weak self] in self?.handleEscape() }
        panel.onFrameChange = { [weak self, weak panel] frame in
            guard let self else { return }
            if self.isLargeWindow {
                if let panel { self.contentSize = panel.contentView?.bounds.size ?? panel.contentLayoutRect.size }
            } else {
                self.updateContentOpacity(for: frame)
            }
        }
        let hostingView = NSHostingView(rootView: NotesPanelView(
            store: store,
            controller: self,
            toolbarPreferences: toolbarPreferences
        ))
        hostingView.sizingOptions = []
        let content = NSView(frame: NSRect(origin: .zero, size: panel.frame.size))
        hostingView.frame = content.bounds
        hostingView.autoresizingMask = [.width, .height]
        content.addSubview(hostingView)
        let resizeView = PanelResizeView(frame: content.bounds)
        resizeView.autoresizingMask = [.width, .height]
        resizeView.edge = edge
        resizeView.onBegin = { [weak self] in self?.beginResize() ?? false }
        resizeView.onResize = { [weak self] delta, edges in self?.resize(by: delta, edges: edges) }
        resizeView.onEnd = { [weak self] in self?.endResize() }
        resizeView.onReset = { [weak self] in self?.resetSize() }
        content.addSubview(resizeView)
        panel.contentView = content
        panel.acceptsKeyboard = false
        self.resizeView = resizeView
        self.panel = panel
        configureGestures(for: panel)
    }

    private func configureGestures(for panel: EdgePanel) {
        gestureHandler.isEnabled = { [weak self, weak panel] in
            guard let self, let panel else { return false }
            return (self.swipeNavigation != nil || !self.isPullingPanel)
                && !self.isChangingWindowMode
                && panel.attachedSheet == nil && !self.isTrackingNoteContextMenu(in: panel.contentView)
        }
        gestureHandler.swipeDirection = { [weak self] in self?.isExpanded == true ? .right : .left }
        gestureHandler.canSwipe = { [weak self, weak panel] direction in
            guard let self else { return false }
            if !self.isExpanded { return direction == .left }
            if self.noteCollection(in: panel?.contentView)?.isQuickPreviewOpen == true {
                return direction == .right
            }
            if self.isLargeWindow && self.isShowingNotes { return direction == .left }
            return direction == .right || self.isShowingNotes
        }
        gestureHandler.canBeginSwipe = { [weak self, weak panel] event in
            guard let self, let content = panel?.contentView else { return false }
            let point = content.convert(event.locationInWindow, from: nil)
            guard content.bounds.contains(point) else { return false }
            if self.isExpanded {
                if self.isLargeWindow { return true }
                return EdgeSurface(edge: self.edge).path(in: content.bounds).contains(point)
            }
            var target = content.hitTest(point)
            while let view = target {
                if let tab = view as? CollapsedTabControl {
                    return tab.isEnabled && !tab.isHiddenOrHasHiddenAncestor
                }
                target = view.superview
            }
            return false
        }
        gestureHandler.canMagnify = { [weak self, weak panel] event in
            guard let self, let panel, self.isExpanded, !self.isChangingWindowMode,
                  !self.isPullingPanel, !self.isSwipingNotes, !self.isTransitioning,
                  let content = panel.contentView else { return false }
            let point = content.convert(event.locationInWindow, from: nil)
            return content.bounds.contains(point) && (self.isLargeWindow
                || EdgeSurface(edge: self.edge).path(in: content.bounds).contains(point))
        }
        gestureHandler.onSwipeBegan = { [weak self] in self?.beginSwipeNavigation() ?? false }
        gestureHandler.onSwipeCancelled = { [weak self] in self?.finishSwipeNavigation(cancelled: true) }
        gestureHandler.onSwipe = { [weak self] in
            guard let self else { return }
            if self.swipeNavigation != nil { self.finishSwipeNavigation(cancelled: false) }
            else if self.isExpanded, self.gestureHandler.activeSwipeDirection == .left { self.closeNotes() }
            else if self.isExpanded { self.navigateBack() }
            else { self.expand() }
        }
        gestureHandler.onMagnificationBegan = { [weak self] in self?.magnificationAmount = 0 }
        gestureHandler.onMagnify = { [weak self] delta in
            guard let self, let amount = self.magnificationAmount else { return }
            self.magnificationAmount = min(2, max(-2, amount + delta))
        }
        gestureHandler.onMagnificationEnded = { [weak self] cancelled in
            guard let self, let amount = self.magnificationAmount else { return }
            self.magnificationAmount = nil
            guard !cancelled else { return }
            if amount >= 0.15 { self.setLargeWindow(true) }
            else if amount <= -0.15 { self.setLargeWindow(false) }
        }
        gestureHandler.onSwipeProgress = { [weak self] progress in
            guard let self else { return }
            switch self.swipeNavigation {
            case .panel:
                guard let pull = self.panelPull else { return }
                let target: CGFloat = pull.startedExpanded ? 0 : 1
                self.updatePanelPullProgress(pull.initialProgress + (target - pull.initialProgress) * progress)
            case .notes:
                self.backGestureProgress = progress
                self.swipeContentView?.present(showingNotes: self.isShowingNotes, progress: progress,
                                              reduceMotion: self.shouldReduceMotion())
            case .quickPreview, nil:
                break
            }
        }
        panel.handleGesture = { [weak self] event in
            guard [.scrollWheel, .magnify, .swipe, .beginGesture, .endGesture, .flagsChanged].contains(event.type) else { return false }
            return self?.gestureHandler.handle(event) ?? false
        }
    }

    private func beginSwipeNavigation() -> Bool {
        guard swipeNavigation == nil, !isPullingPanel,
              let direction = gestureHandler.activeSwipeDirection,
              let panel, panel.attachedSheet == nil else { return false }
        if noteCollection(in: panel.contentView)?.isQuickPreviewOpen == true {
            swipeNavigation = .quickPreview
        } else if !isExpanded || (isShowingNotes && direction == .right) {
            guard beginPanelPull() else { return false }
            swipeNavigation = .panel
        } else {
            commitEditorInput()
            swipeFirstResponder = panel.firstResponder
            panel.makeFirstResponder(nil)
            swipeNavigation = .notes(showing: direction == .right)
            isSwipingToNotes = direction == .right
            isSwipingFromNotes = direction == .left
            swipeContentView?.present(showingNotes: isShowingNotes, progress: 0, reduceMotion: shouldReduceMotion())
        }
        return true
    }

    private func finishSwipeNavigation(cancelled: Bool) {
        guard let navigation = swipeNavigation else { return }
        swipeNavigation = nil
        switch navigation {
        case .panel:
            // Swipe progress has already reached its endpoint; no second animation is needed.
            endPanelPull(cancelled)
        case let .notes(showing):
            let previousResponder = swipeFirstResponder
            swipeFirstResponder = nil
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                if !cancelled {
                    panel?.makeFirstResponder(nil)
                    isShowingNotes = showing
                    focusRequest = UUID()
                }
                isSwipingToNotes = false
                isSwipingFromNotes = false
                backGestureProgress = 0
                swipeContentView?.present(showingNotes: isShowingNotes, progress: nil,
                                          reduceMotion: shouldReduceMotion())
            }
            if cancelled { restoreFocusAfterGesture(previousResponder) }
        case .quickPreview:
            if !cancelled { noteCollection(in: panel?.contentView)?.closeQuickPreview() }
        }
    }

    func navigateBack() {
        guard isExpanded, !isPullingPanel, panel?.attachedSheet == nil else { return }
        if let collection = noteCollection(in: panel?.contentView), collection.isQuickPreviewOpen {
            collection.closeQuickPreview()
        } else if isShowingNotes {
            collapse()
        } else {
            toggleNotes()
        }
    }

    func beginPanelPull() -> Bool {
        guard !isLargeWindow, panelPull == nil, let panel, let screen = attachedScreen,
              panel.attachedSheet == nil, !isTrackingNoteContextMenu(in: panel.contentView) else { return false }
        noteCollection(in: panel.contentView)?.closeQuickPreview()
        commitEditorInput()
        endResize()
        gestureHandler.cancel()
        cancelFrameAnimation()
        let collapsed = frame(on: screen, expanded: false)
        let expanded = frame(on: screen, expanded: true)
        let initialProgress = min(1, max(0, (panel.frame.width - collapsed.width)
                                         / max(1, expanded.width - collapsed.width)))
        panelPull = PanelPull(startedExpanded: isExpanded, initialProgress: initialProgress,
                              initialFrame: panel.frame, collapsed: collapsed,
                              expanded: expanded, firstResponder: panel.firstResponder,
                              progress: initialProgress)
        panel.makeFirstResponder(nil)
        expansionFrames = (collapsed, expanded)
        isPullingPanel = true
        isTransitioning = true
        resizeView?.isEnabled = false
        return true
    }

    func updatePanelPull(_ translation: CGFloat) {
        guard translation.isFinite, let pull = panelPull else { return }
        let distance = max(1, pull.expanded.width - pull.collapsed.width)
        let direction: CGFloat = edge == .right ? -1 : 1
        updatePanelPullProgress(pull.initialProgress + translation * direction / distance)
    }

    private func updatePanelPullProgress(_ progress: CGFloat) {
        guard progress.isFinite, var pull = panelPull, let panel else { return }
        pull.progress = min(1, max(0, progress))
        panelPull = pull
        let progress = pull.progress
        if progress == pull.initialProgress {
            panel.setFrame(pull.initialFrame, display: true)
            return
        }
        let start: NSRect
        let end: NSRect
        let amount: CGFloat
        if progress < pull.initialProgress {
            start = pull.collapsed
            end = pull.initialFrame
            amount = progress / pull.initialProgress
        } else {
            start = pull.initialFrame
            end = pull.expanded
            amount = (progress - pull.initialProgress) / (1 - pull.initialProgress)
        }
        // A native animation rounds width, height and origin independently. Interpolate
        // through its captured frame so taking over never reconstructs a different shape.
        // Integral dimensions keep NSWindow alignment from moving the attached edge by one point.
        panel.setFrame(interpolatedFrame(from: start, to: end, progress: amount,
                                         attachedX: edge == .right ? pull.collapsed.maxX : pull.collapsed.minX),
                       display: true)
    }

    func endPanelPull(_ cancelled: Bool, velocity: CGFloat = 0) {
        guard let pull = panelPull, let panel else { return }
        panelPull = nil
        isPullingPanel = false
        let distance = max(1, pull.expanded.width - pull.collapsed.width)
        let travelled = abs(pull.progress - pull.initialProgress) * distance
        let expansionVelocity = velocity * (edge == .right ? -1 : 1)
        let isFlick = velocity.isFinite && abs(velocity) >= 650 && travelled >= min(24, distance / 4)
        let expands = cancelled ? pull.startedExpanded
            : isFlick ? expansionVelocity > 0 : pull.progress >= 0.5
        isExpanded = expands
        panel.acceptsKeyboard = expands
        if expands {
            if !pull.startedExpanded { focusRequest = UUID() }
            if presentsPanel {
                NSApplication.shared.activate(ignoringOtherApps: true)
                panel.makeKeyAndOrderFront(nil)
            }
        } else {
            isShowingNotes = false
            panel.makeFirstResponder(nil)
            panel.resignKey()
        }
        if !cancelled && expands != pull.startedExpanded { haptics.alignment() }
        reposition(animated: true, changesExpansion: true)
        if expands && pull.startedExpanded { restoreFocusAfterGesture(pull.firstResponder) }
    }

    private func restoreFocusAfterGesture(_ responder: NSResponder?) {
        guard let responder = responder as? NSView else { return }
        let request = focusRequest
        // Disabled native controls can lose first responder. Wait for SwiftUI to re-enable
        // the same view, and leave any subsequent navigation's focus request alone.
        DispatchQueue.main.async { [weak self, weak responder] in
            guard let self, let panel = self.panel, let responder, self.isExpanded,
                  !self.isPullingPanel, !self.isSwipingNotes,
                  self.focusRequest == request, responder.window === panel else { return }
            panel.makeFirstResponder(responder)
        }
    }

    private func cancelPanelPull() {
        guard panelPull != nil else { return }
        endPanelPull(true)
    }

    private func installEventMonitors() {
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.isExpanded, !self.isPinned, !self.isLargeWindow,
                      let panel = self.panel,
                      !panel.frame.contains(NSEvent.mouseLocation) else { return }
                self.collapse()
            }
        }

        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 53, self.isExpanded,
                  let panel = self.panel, event.window === panel,
                  panel.attachedSheet == nil else { return event }
            if let editor = panel.firstResponder as? MarkdownTextView, editor.isShowingCommandMenu {
                return event
            }
            if self.isTrackingNoteContextMenu(in: panel.contentView) { return event }
            self.handleEscape()
            return nil
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.resizeView?.isEnabled = false
                self?.reposition(animated: false)
            }
        }
        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard self?.shouldReduceMotion() == true else { return }
                self?.reposition(animated: false)
            }
        }
    }

    func toggle() {
        if panel?.isMiniaturized == true {
            panel?.deminiaturize(nil)
            if presentsPanel {
                NSApplication.shared.activate(ignoringOtherApps: true)
                panel?.makeKeyAndOrderFront(nil)
            }
        } else {
            isExpanded ? collapse() : expand()
        }
    }

    func createNote() {
        guard panel?.attachedSheet == nil else { return }
        gestureHandler.cancel()
        commitEditorInput()
        isShowingNotes = false
        isPreviewingMarkdown = false
        isShowingMarkdownSource = false
        store.createNote()
        if isExpanded {
            focusRequest = UUID()
        } else {
            expand()
        }
    }

    func toggleMarkdownPreview() {
        guard panel?.attachedSheet == nil else { return }
        gestureHandler.cancel()
        commitEditorInput()
        isShowingNotes = false
        isPreviewingMarkdown.toggle()
        if isExpanded {
            focusRequest = UUID()
        } else {
            expand()
        }
    }

    func toggleMarkdownSource() {
        guard panel?.attachedSheet == nil else { return }
        gestureHandler.cancel()
        commitEditorInput()
        isShowingNotes = false
        isPreviewingMarkdown = false
        isShowingMarkdownSource.toggle()
        if isExpanded {
            focusRequest = UUID()
        } else {
            expand()
        }
    }

    func expand() {
        if panel?.isMiniaturized == true { panel?.deminiaturize(nil) }
        cancelPanelPull()
        guard !isExpanded, let panel, panel.attachedSheet == nil else { return }
        isExpanded = true
        focusRequest = UUID()
        panel.acceptsKeyboard = true
        if presentsPanel {
            NSApplication.shared.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        }
        reposition(animated: true, changesExpansion: true)
    }

    func collapse() {
        if isLargeWindow {
            guard canToggleLargeWindow else { return }
            changeWindowMode(toLargeWindow: false) { [weak self] in self?.collapse() }
            return
        }
        cancelPanelPull()
        guard isExpanded, panel?.attachedSheet == nil else { return }
        gestureHandler.cancel()
        noteCollection(in: panel?.contentView)?.closeQuickPreview()
        commitEditorInput()
        resizeView?.isEnabled = false
        isExpanded = false
        isShowingNotes = false
        panel?.acceptsKeyboard = false
        panel?.makeFirstResponder(nil)
        panel?.resignKey()
        reposition(animated: true, changesExpansion: true)
    }

    func toggleNotes() {
        guard panel?.attachedSheet == nil else { return }
        gestureHandler.cancel()
        if isShowingNotes {
            closeNotes()
        } else {
            commitEditorInput()
            panel?.makeFirstResponder(nil)
            isShowingNotes = true
            focusRequest = UUID()
        }
    }

    func closeNotes() {
        guard isShowingNotes, panel?.attachedSheet == nil else { return }
        gestureHandler.cancel()
        isShowingNotes = false
        focusRequest = UUID()
    }

    func showNote(_ id: UUID) {
        guard panel?.attachedSheet == nil, store.notes.contains(where: { $0.id == id }) else { return }
        gestureHandler.cancel()
        commitEditorInput()
        store.selectNote(id)
        isShowingNotes = false
        isPreviewingMarkdown = false
        isShowingMarkdownSource = false
        focusRequest = UUID()
    }

    func handleEscape() {
        if isPullingPanel { cancelPanelPull() }
        else if let collection = noteCollection(in: panel?.contentView), collection.isQuickPreviewOpen {
            collection.closeQuickPreview()
        } else if isLargeWindow { setLargeWindow(false) }
        else if isShowingNotes { closeNotes() } else { collapse() }
    }

    func setEdge(_ edge: ScreenEdge) {
        guard !isLargeWindow, self.edge != edge, panel?.attachedSheet == nil else { return }
        gestureHandler.cancel()
        cancelPanelPull()
        resizeView?.isEnabled = false
        self.edge = edge
        defaults.set(edge.rawValue, forKey: edgePreferenceKey)
        resizeView?.edge = edge
        reposition(animated: false)
    }

    func resetSize() {
        guard !isLargeWindow, panel?.attachedSheet == nil else { return }
        endResize()
        preferredSize = PanelGeometry.defaultSize
        expandedCenterY = nil
        defaults.removeObject(forKey: Self.widthPreferenceKey)
        defaults.removeObject(forKey: Self.heightPreferenceKey)
        reposition(animated: isExpanded)
    }

    func adjustSize(by amount: CGFloat) {
        guard !isLargeWindow, let screen = attachedScreen, panel?.attachedSheet == nil else { return }
        endResize()
        let current = frame(on: screen, expanded: true)
        preferredSize = NSSize(width: current.width + amount, height: current.height + amount)
        preferredSize = frame(on: screen, expanded: true).size
        saveSize()
        reposition(animated: isExpanded)
    }

    private func beginResize() -> Bool {
        guard isExpanded, !isLargeWindow, !isPullingPanel, let panel, panel.attachedSheet == nil else { return false }
        gestureHandler.cancel()
        cancelFrameAnimation()
        resizeStartFrame = panel.frame
        resizeSnap = []
        hasResizeFeedbackBaseline = false
        haptics.resetResize()
        return true
    }

    private func resize(by delta: NSPoint, edges: PanelResizeEdges) {
        guard let start = resizeStartFrame, let panel, let screen = attachedScreen, isExpanded else { return }
        if !hasResizeFeedbackBaseline {
            haptics.resetResize(boundaries: resizeBoundaries(for: start, from: start, edges: edges, screen: screen))
            hasResizeFeedbackBaseline = true
        }
        var target = PanelGeometry.resizedFrame(from: start, delta: delta, edges: edges,
                                              screenFrame: screen.frame, visibleFrame: screen.visibleFrame,
                                              edge: edge)
        var snappedDelta = delta
        if edges.contains(.width) {
            let snaps = abs(target.width - PanelGeometry.defaultSize.width) <= (resizeSnap.contains(.width) ? 12 : 6)
            if snaps {
                snappedDelta.x = (PanelGeometry.defaultSize.width - start.width) * (edge == .right ? -1 : 1)
                resizeSnap.insert(.width)
            } else { resizeSnap.remove(.width) }
        }
        if !edges.intersection([.top, .bottom]).isEmpty {
            let snaps = abs(target.height - PanelGeometry.defaultSize.height) <= (resizeSnap.contains(.top) ? 12 : 6)
            if snaps {
                snappedDelta.y = (PanelGeometry.defaultSize.height - start.height) * (edges.contains(.top) ? 1 : -1)
                resizeSnap.insert(.top)
            } else { resizeSnap.remove(.top) }
        }
        target = PanelGeometry.resizedFrame(from: start, delta: snappedDelta, edges: edges,
                                            screenFrame: screen.frame, visibleFrame: screen.visibleFrame, edge: edge)
        haptics.updateResizeBoundaries(resizeBoundaries(for: target, from: start, edges: edges, screen: screen))
        contentSize = target.size
        preferredSize = target.size
        expandedCenterY = target.midY
        panel.setFrame(target, display: true)
    }

    private func endResize() {
        guard resizeStartFrame != nil else { return }
        resizeStartFrame = nil
        resizeSnap = []
        hasResizeFeedbackBaseline = false
        haptics.resetResize()
        saveSize()
    }

    private func resizeBoundaries(for target: NSRect, from start: NSRect,
                                  edges: PanelResizeEdges, screen: NSScreen) -> Set<PanelHaptics.ResizeBoundary> {
        let limits = [-1_000_000.0, 1_000_000.0].map { distance in
            PanelGeometry.resizedFrame(from: start, delta: NSPoint(x: distance, y: distance), edges: edges,
                                       screenFrame: screen.frame, visibleFrame: screen.visibleFrame, edge: edge)
        }
        var boundaries = Set<PanelHaptics.ResizeBoundary>()
        if edges.contains(.width) {
            if abs(target.width - limits.map(\.width).min()!) < 0.5 { boundaries.insert(.minimumWidth) }
            if abs(target.width - limits.map(\.width).max()!) < 0.5 { boundaries.insert(.maximumWidth) }
            if abs(target.width - PanelGeometry.defaultSize.width) < 0.5 { boundaries.insert(.standardWidth) }
        }
        if !edges.intersection([.top, .bottom]).isEmpty {
            if abs(target.height - limits.map(\.height).min()!) < 0.5 { boundaries.insert(.minimumHeight) }
            if abs(target.height - limits.map(\.height).max()!) < 0.5 { boundaries.insert(.maximumHeight) }
            if abs(target.height - PanelGeometry.defaultSize.height) < 0.5 { boundaries.insert(.standardHeight) }
        }
        return boundaries
    }

    private func saveSize() {
        defaults.set(preferredSize.width, forKey: Self.widthPreferenceKey)
        defaults.set(preferredSize.height, forKey: Self.heightPreferenceKey)
    }

    func shutdown() {
        gestureHandler.cancel()
        panelPull = nil
        isExpanded = false
        contentOpacity = 0
        isPullingPanel = false
        isTransitioning = false
        isSwipingToNotes = false
        isSwipingFromNotes = false
        swipeFirstResponder = nil
        windowModeAnimation?.cancel()
        windowModeAnimation = nil
        finishWindowModeTransition = nil
        isLargeWindow = false
        isChangingWindowMode = false
        magnificationAmount = nil
        backGestureProgress = 0
        resizeView?.isEnabled = false
        cancelFrameAnimation()
        shortcut = nil
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        if let accessibilityObserver { NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver) }
        outsideClickMonitor = nil
        escapeMonitor = nil
        screenObserver = nil
        accessibilityObserver = nil
        panel?.orderOut(nil)
        panel?.delegate = nil
        panel = nil
        resizeView = nil
        presentsPanel = false
    }

    private var initialScreen: NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func commitEditorInput() {
        guard let editor = panel?.firstResponder as? MarkdownTextView, editor.isEditable else { return }
        if editor.hasMarkedText() { editor.unmarkText() }
        store.updateBody(editor.string, for: store.selectedNoteID)
    }

    private func isTrackingNoteContextMenu(in view: NSView?) -> Bool {
        guard let view else { return false }
        if let collection = view as? NotesCollectionView, collection.isContextMenuOpen { return true }
        return view.subviews.contains { isTrackingNoteContextMenu(in: $0) }
    }

    private func noteCollection(in view: NSView?) -> NotesCollectionView? {
        guard let view else { return nil }
        if let collection = view as? NotesCollectionView { return collection }
        return view.subviews.lazy.compactMap { self.noteCollection(in: $0) }.first
    }

    private var attachedScreen: NSScreen? {
        if let attachedDisplayID,
           let screen = NSScreen.screens.first(where: { displayID(for: $0) == attachedDisplayID }) {
            return screen
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private func frame(on screen: NSScreen, expanded: Bool) -> NSRect {
        var target: NSRect
        if expanded {
            target = PanelGeometry.expandedFrame(screenFrame: screen.frame, visibleFrame: screen.visibleFrame,
                                                 edge: edge, size: preferredSize, centerY: expandedCenterY)
        } else {
            target = PanelGeometry.collapsedFrame(screenFrame: screen.frame, visibleFrame: screen.visibleFrame, edge: edge)
        }
        // Match NSWindow's point alignment without enlarging the initial tab by one point.
        target.origin.y.round(.down)
        return target
    }

    private func reposition(animated: Bool, changesExpansion: Bool = false) {
        guard let panel, let screen = attachedScreen else { return }
        guard !isLargeWindow else {
            windowModeAnimation?.cancel()
            windowModeAnimation = nil
            finishWindowModeTransition?()
            if isLargeWindow {
                let visible = (panel.screen ?? screen).visibleFrame
                panel.setFrame(PanelGeometry.constrainedWindowFrame(panel.frame, visibleFrame: visible), display: true)
            }
            contentSize = panel.contentView?.bounds.size ?? panel.contentLayoutRect.size
            return
        }
        gestureHandler.cancel()
        if let pull = panelPull {
            panelPull = nil
            isPullingPanel = false
            isExpanded = pull.startedExpanded
            panel.acceptsKeyboard = isExpanded
        }
        cancelFrameAnimation()
        attachedDisplayID = displayID(for: screen)
        let target = frame(on: screen, expanded: isExpanded)
        contentSize = frame(on: screen, expanded: true).size
        resizeView?.isEnabled = false

        let completion = { [weak self, weak panel] in
            guard let self, let panel else { return }
            self.expansionFrames = nil
            self.contentOpacity = self.isExpanded ? 1 : 0
            self.isTransitioning = false
            self.resizeView?.isEnabled = self.isExpanded
            if !self.isExpanded && self.presentsPanel {
                panel.makeFirstResponder(nil)
                panel.orderOut(nil)
                panel.orderFrontRegardless()
                if NSApplication.shared.isActive,
                   NSApplication.shared.keyWindow == nil || NSApplication.shared.keyWindow === panel {
                    NSApplication.shared.deactivate()
                }
            }
        }

        guard animated, !shouldReduceMotion(),
              panel.frame != target else {
            panel.setFrame(target, display: true)
            completion()
            return
        }

        let start = panel.frame
        let duration: TimeInterval
        let baseDuration = isExpanded ? 0.12 : 0.10
        if changesExpansion {
            let collapsed = frame(on: screen, expanded: false)
            let expanded = frame(on: screen, expanded: true)
            expansionFrames = (collapsed, expanded)
            updateContentOpacity(for: panel.frame)
            let fullDistance = frameDistance(from: collapsed, to: expanded)
            let remainingDistance = frameDistance(from: panel.frame, to: target)
            duration = max(0.025, baseDuration * min(1, remainingDistance / max(1, fullDistance)))
        } else {
            contentOpacity = isExpanded ? 1 : 0
            duration = 0.10
        }
        isTransitioning = true
        frameAnimation = PanelMotion.animate(duration: duration, update: { [weak self, weak panel] progress in
            guard let self, let panel else { return }
            panel.setFrame(self.interpolatedFrame(from: start, to: target, progress: progress,
                                                  attachedX: changesExpansion
                                                    ? (self.edge == .right ? target.maxX : target.minX) : nil),
                           display: true)
        }, completion: { [weak self] in
            self?.frameAnimation = nil
            completion()
        })
    }

    private func cancelFrameAnimation() {
        let animation = frameAnimation
        frameAnimation = nil
        expansionFrames = nil
        animation?.cancel()
    }

    private func frameDistance(from start: NSRect, to end: NSRect) -> CGFloat {
        max(abs(end.minX - start.minX), abs(end.minY - start.minY),
            abs(end.width - start.width), abs(end.height - start.height))
    }

    private func interpolatedFrame(from start: NSRect, to end: NSRect, progress: CGFloat,
                                   attachedX: CGFloat?) -> NSRect {
        let width = (start.width + (end.width - start.width) * progress).rounded()
        let y = (start.minY + (end.minY - start.minY) * progress).rounded(.down)
        // NSWindow aligns its frame to whole points. Derive the top from the center
        // instead of rounding height independently, which makes a horizontal pull bob.
        let centerY = start.midY + (end.midY - start.midY) * progress
        let height = (2 * (centerY - y)).rounded()
        let x = attachedX.map { edge == .right ? $0 - width : $0 }
            ?? (start.minX + (end.minX - start.minX) * progress)
        return NSRect(x: x, y: y, width: width, height: height)
    }

    private func updateContentOpacity(for frame: NSRect) {
        guard let (collapsed, expanded) = expansionFrames else { return }
        let widthProgress = (frame.width - collapsed.width) / max(1, expanded.width - collapsed.width)
        // The surface clips the document. Keep text readable instead of fading it
        // for most of a short transition, and avoid publishing every animation frame.
        let opacity = widthProgress > 0 ? 1.0 : 0.0
        if contentOpacity != opacity { contentOpacity = opacity }
    }

    func setLargeWindow(_ enabled: Bool) {
        guard canToggleLargeWindow, enabled != isLargeWindow else { return }
        changeWindowMode(toLargeWindow: enabled)
    }

    private func changeWindowMode(toLargeWindow enabled: Bool, completion: (() -> Void)? = nil) {
        guard let panel, let screen = attachedScreen else { return }
        if panel.isMiniaturized { panel.deminiaturize(nil) }
        gestureHandler.cancel()
        commitEditorInput()
        noteCollection(in: panel.contentView)?.closeQuickPreview()
        let responder = panel.firstResponder
        cancelFrameAnimation()
        isChangingWindowMode = true
        contentOpacity = 1
        resizeView?.isEnabled = false

        let target: NSRect
        if enabled {
            isLargeWindow = true
            panel.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.appearance = NSAppearance(named: .darkAqua)
            panel.backgroundColor = .black
            panel.hasShadow = true
            panel.isMovable = true
            panel.level = .normal
            panel.collectionBehavior = [.managed, .fullScreenNone, .fullScreenDisallowsTiling]
            target = PanelGeometry.largeWindowFrame(visibleFrame: screen.visibleFrame)
            panel.minSize = NSSize(width: min(480, target.width), height: min(360, target.height))
        } else {
            // Keep the detached layout until the return animation reaches the display edge.
            panel.minSize = .zero
            target = frame(on: screen, expanded: true)
        }
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isEnabled = false
        }
        let finish = { [weak self, weak panel, weak responder] in
            guard let self, let panel else { return }
            self.finishWindowModeTransition = nil
            self.windowModeAnimation = nil
            if enabled {
                let visible = (panel.screen ?? self.attachedScreen)?.visibleFrame ?? screen.visibleFrame
                panel.setFrame(PanelGeometry.constrainedWindowFrame(target, visibleFrame: visible), display: true)
            } else {
                panel.styleMask = [.borderless]
                panel.titleVisibility = .visible
                panel.titlebarAppearsTransparent = false
                panel.appearance = nil
                panel.backgroundColor = .clear
                panel.hasShadow = false
                panel.isMovable = false
                panel.level = .floating
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
                // Removing the title bar changes the frame; restore the exact edge geometry.
                let restoredFrame = self.attachedScreen.map { self.frame(on: $0, expanded: true) } ?? target
                panel.setFrame(restoredFrame, display: true)
                self.isLargeWindow = false
            }
            for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                panel.standardWindowButton(button)?.isEnabled = true
            }
            self.contentSize = panel.contentView?.bounds.size ?? panel.contentLayoutRect.size
            self.contentOpacity = 1
            self.isChangingWindowMode = false
            self.resizeView?.isEnabled = !enabled && self.isExpanded
            self.haptics.transition()
            self.restoreFocusAfterGesture(responder)
            completion?()
        }
        finishWindowModeTransition = finish
        let start = panel.frame
        guard !shouldReduceMotion(), start != target else {
            panel.setFrame(target, display: true)
            finish()
            return
        }
        windowModeAnimation = PanelMotion.animate(duration: 0.18, update: { [weak self, weak panel] progress in
            guard let self, let panel else { return }
            panel.setFrame(self.interpolatedFrame(from: start, to: target, progress: progress, attachedX: nil),
                           display: true)
        }, completion: finish)
    }

    func windowDidResize(_ notification: Notification) {
        guard let panel, notification.object as? NSWindow === panel, isLargeWindow else { return }
        contentSize = panel.contentView?.bounds.size ?? panel.contentLayoutRect.size
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        guard notification.object as? NSWindow === panel, isChangingWindowMode else { return }
        windowModeAnimation?.cancel()
        windowModeAnimation = nil
        finishWindowModeTransition?()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === panel else { return true }
        collapse()
        return false
    }

    func windowShouldZoom(_ window: NSWindow, toFrame newFrame: NSRect) -> Bool {
        if window === panel { setLargeWindow(!isLargeWindow) }
        return false
    }
}

@MainActor
private final class EdgePanel: NSPanel {
    var acceptsKeyboard = true
    var onEscape: (() -> Void)?
    var onFrameChange: ((NSRect) -> Void)?
    var handleGesture: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { acceptsKeyboard }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type != .scrollWheel, handleGesture?(event) == true { return }
        super.sendEvent(event)
    }

    override func wantsScrollEventsForSwipeTracking(on axis: NSEvent.GestureAxis) -> Bool {
        axis == .horizontal
    }

    override func scrollWheel(with event: NSEvent) {
        if handleGesture?(event) == true { return }
        super.scrollWheel(with: event)
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(frameRect, display: flag)
        onFrameChange?(frame)
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
