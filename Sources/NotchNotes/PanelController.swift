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
final class PanelController: NSObject, ObservableObject, NSAnimationDelegate {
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

    private let store: NotesStore
    private let toolbarPreferences: ToolbarPreferences
    private let defaults: UserDefaults
    private let shouldReduceMotion: () -> Bool
    private var panel: EdgePanel?
    private var resizeView: PanelResizeView?
    private var resizeStartFrame: NSRect?
    private var preferredSize: NSSize
    private var expandedCenterY: CGFloat?
    private var frameAnimation: NSViewAnimation?
    private var animationCompletion: (() -> Void)?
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
         shouldReduceMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }) {
        self.store = store
        self.toolbarPreferences = toolbarPreferences
        self.defaults = defaults
        self.textPreferences = textPreferences ?? DocumentTextPreferences(defaults: defaults)
        self.shouldReduceMotion = shouldReduceMotion
        edge = ScreenEdge(rawValue: defaults.string(forKey: "panel.screenEdge") ?? "") ?? .right
        let width = defaults.double(forKey: Self.widthPreferenceKey)
        let height = defaults.double(forKey: Self.heightPreferenceKey)
        preferredSize = NSSize(width: width.isFinite && width > 0 ? width : PanelGeometry.defaultSize.width,
                               height: height.isFinite && height > 0 ? height : PanelGeometry.defaultSize.height)
        super.init()
    }

    var window: NSPanel? { panel }
    var showsCollapsedTab: Bool { !isExpanded && !isTransitioning }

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
        panel.onFrameChange = { [weak self] frame in self?.updateContentOpacity(for: frame) }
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
    }

    private func installEventMonitors() {
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.isExpanded, !self.isPinned,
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
        isExpanded ? collapse() : expand()
    }

    func createNote() {
        guard panel?.attachedSheet == nil else { return }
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
        guard isExpanded, panel?.attachedSheet == nil else { return }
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
        isShowingNotes = false
        focusRequest = UUID()
    }

    func showNote(_ id: UUID) {
        guard panel?.attachedSheet == nil, store.notes.contains(where: { $0.id == id }) else { return }
        commitEditorInput()
        store.selectNote(id)
        isShowingNotes = false
        isPreviewingMarkdown = false
        isShowingMarkdownSource = false
        focusRequest = UUID()
    }

    func handleEscape() {
        if isShowingNotes { closeNotes() } else { collapse() }
    }

    func setEdge(_ edge: ScreenEdge) {
        guard self.edge != edge, panel?.attachedSheet == nil else { return }
        resizeView?.isEnabled = false
        self.edge = edge
        defaults.set(edge.rawValue, forKey: edgePreferenceKey)
        resizeView?.edge = edge
        reposition(animated: false)
    }

    func resetSize() {
        guard panel?.attachedSheet == nil else { return }
        endResize()
        preferredSize = PanelGeometry.defaultSize
        expandedCenterY = nil
        defaults.removeObject(forKey: Self.widthPreferenceKey)
        defaults.removeObject(forKey: Self.heightPreferenceKey)
        reposition(animated: isExpanded)
    }

    func adjustSize(by amount: CGFloat) {
        guard let screen = attachedScreen, panel?.attachedSheet == nil else { return }
        endResize()
        let current = frame(on: screen, expanded: true)
        preferredSize = NSSize(width: current.width + amount, height: current.height + amount)
        preferredSize = frame(on: screen, expanded: true).size
        saveSize()
        reposition(animated: isExpanded)
    }

    private func beginResize() -> Bool {
        guard isExpanded, let panel, panel.attachedSheet == nil else { return false }
        cancelFrameAnimation()
        resizeStartFrame = panel.frame
        return true
    }

    private func resize(by delta: NSPoint, edges: PanelResizeEdges) {
        guard let start = resizeStartFrame, let panel, let screen = attachedScreen, isExpanded else { return }
        let target = PanelGeometry.resizedFrame(from: start, delta: delta, edges: edges,
                                              screenFrame: screen.frame, visibleFrame: screen.visibleFrame,
                                              edge: edge)
        contentSize = target.size
        preferredSize = target.size
        expandedCenterY = target.midY
        panel.setFrame(target, display: true)
    }

    private func endResize() {
        guard resizeStartFrame != nil else { return }
        resizeStartFrame = nil
        saveSize()
    }

    private func saveSize() {
        defaults.set(preferredSize.width, forKey: Self.widthPreferenceKey)
        defaults.set(preferredSize.height, forKey: Self.heightPreferenceKey)
    }

    func shutdown() {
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

        let animation = NSViewAnimation(viewAnimations: [[
            .target: panel,
            .startFrame: NSValue(rect: panel.frame),
            .endFrame: NSValue(rect: target)
        ]])
        let baseDuration = isExpanded ? 0.24 : 0.20
        if changesExpansion {
            let collapsed = frame(on: screen, expanded: false)
            let expanded = frame(on: screen, expanded: true)
            expansionFrames = (collapsed, expanded)
            updateContentOpacity(for: panel.frame)
            let fullDistance = frameDistance(from: collapsed, to: expanded)
            let remainingDistance = frameDistance(from: panel.frame, to: target)
            animation.duration = max(0.07, baseDuration * min(1, remainingDistance / max(1, fullDistance)))
        } else {
            contentOpacity = isExpanded ? 1 : 0
            animation.duration = 0.18
        }
        isTransitioning = true
        animation.animationCurve = changesExpansion && isExpanded ? .easeOut : .easeInOut
        animation.animationBlockingMode = .nonblocking
        animation.frameRate = Float(max(60, screen.maximumFramesPerSecond))
        animation.delegate = self
        frameAnimation = animation
        animationCompletion = completion
        animation.start()
    }

    private func cancelFrameAnimation() {
        let animation = frameAnimation
        frameAnimation = nil
        animationCompletion = nil
        expansionFrames = nil
        animation?.stop()
    }

    private func frameDistance(from start: NSRect, to end: NSRect) -> CGFloat {
        max(abs(end.minX - start.minX), abs(end.minY - start.minY),
            abs(end.width - start.width), abs(end.height - start.height))
    }

    private func updateContentOpacity(for frame: NSRect) {
        guard let (collapsed, expanded) = expansionFrames else { return }
        let widthProgress = (frame.width - collapsed.width) / max(1, expanded.width - collapsed.width)
        let heightProgress = (frame.height - collapsed.height) / max(1, expanded.height - collapsed.height)
        let progress = min(widthProgress, heightProgress)
        // Reveal text once the surface has room for it, following the actual window frame.
        let reveal = min(1, max(0, (progress - 0.18) / 0.62))
        contentOpacity = Double(reveal * reveal * (3 - 2 * reveal))
    }

    nonisolated func animationDidEnd(_ animation: NSAnimation) {
        // Nonblocking animations started here run on the main run loop.
        MainActor.assumeIsolated {
            guard animation === frameAnimation else { return }
            let completion = animationCompletion
            frameAnimation = nil
            animationCompletion = nil
            completion?()
        }
    }
}

@MainActor
private final class EdgePanel: NSPanel {
    var acceptsKeyboard = true
    var onEscape: (() -> Void)?
    var onFrameChange: ((NSRect) -> Void)?

    override var canBecomeKey: Bool { acceptsKeyboard }
    override var canBecomeMain: Bool { false }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(frameRect, display: flag)
        onFrameChange?(frame)
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
