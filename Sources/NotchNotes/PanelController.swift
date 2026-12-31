import AppKit
import Combine
import NotesCore
import NotesEditor
import QuartzCore
import SwiftUI

enum ScreenEdge: String, CaseIterable {
    case left
    case right
}

@MainActor
final class PanelController: NSObject, ObservableObject {
    @Published private(set) var isExpanded = false
    @Published var isPinned = false
    @Published private(set) var isPreviewingMarkdown = false
    @Published private(set) var isShowingMarkdownSource = false
    @Published private(set) var isShowingNotes = false
    @Published private(set) var edge: ScreenEdge
    @Published private(set) var shortcutError: String?
    @Published private(set) var focusRequest = UUID()

    private let store: NotesStore
    private let toolbarPreferences: ToolbarPreferences
    private var panel: EdgePanel?
    private var shortcut: GlobalShortcut?
    private var outsideClickMonitor: Any?
    private var escapeMonitor: Any?
    private var screenObserver: NSObjectProtocol?
    private var attachedDisplayID: CGDirectDisplayID?
    private var animationID = UUID()
    private let edgePreferenceKey = "panel.screenEdge"

    init(store: NotesStore, toolbarPreferences: ToolbarPreferences) {
        self.store = store
        self.toolbarPreferences = toolbarPreferences
        edge = ScreenEdge(rawValue: UserDefaults.standard.string(forKey: "panel.screenEdge") ?? "") ?? .right
        super.init()
    }

    func start() {
        guard panel == nil, let screen = initialScreen else { return }
        attachedDisplayID = displayID(for: screen)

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
        let hostingView = NSHostingView(rootView: NotesPanelView(
            store: store,
            controller: self,
            toolbarPreferences: toolbarPreferences
        ))
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        self.panel = panel
        panel.orderFrontRegardless()

        shortcut = GlobalShortcut { [weak self] in self?.toggle() }
        shortcutError = shortcut?.errorMessage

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
            Task { @MainActor [weak self] in self?.reposition(animated: false) }
        }
    }

    func toggle() {
        isExpanded ? collapse() : expand()
    }

    func createNote() {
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
        guard !isExpanded, let panel else { return }
        isExpanded = true
        panel.acceptsKeyboard = true
        NSApplication.shared.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        reposition(animated: true)
    }

    func collapse() {
        guard isExpanded else { return }
        isExpanded = false
        isShowingNotes = false
        reposition(animated: true)
    }

    func toggleNotes() {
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
        guard isShowingNotes else { return }
        isShowingNotes = false
        focusRequest = UUID()
    }

    func showNote(_ id: UUID) {
        guard store.notes.contains(where: { $0.id == id }) else { return }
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
        guard self.edge != edge else { return }
        self.edge = edge
        UserDefaults.standard.set(edge.rawValue, forKey: edgePreferenceKey)
        reposition(animated: false)
    }

    func shutdown() {
        animationID = UUID()
        shortcut = nil
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        outsideClickMonitor = nil
        escapeMonitor = nil
        screenObserver = nil
        panel?.orderOut(nil)
        panel = nil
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
        let width: CGFloat = expanded ? min(380, screen.visibleFrame.width) : 16
        let height: CGFloat = expanded ? min(520, max(76, screen.visibleFrame.height - 48)) : 76
        let x = edge == .right ? screen.frame.maxX - width : screen.frame.minX
        let y = screen.visibleFrame.midY - height / 2
        return NSRect(x: x, y: y, width: width, height: height)
    }

    private func reposition(animated: Bool) {
        guard let panel, let screen = attachedScreen else { return }
        attachedDisplayID = displayID(for: screen)
        let target = frame(on: screen, expanded: isExpanded)
        let currentAnimation = UUID()
        animationID = currentAnimation

        let completion = { [weak self, weak panel] in
            guard let self, let panel, self.animationID == currentAnimation else { return }
            if self.isExpanded {
                self.focusRequest = UUID()
            } else {
                panel.makeFirstResponder(nil)
                panel.orderOut(nil)
                panel.orderFrontRegardless()
                if NSApplication.shared.isActive,
                   NSApplication.shared.keyWindow == nil || NSApplication.shared.keyWindow === panel {
                    NSApplication.shared.deactivate()
                }
            }
        }

        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel.setFrame(target, display: true)
            completion()
            return
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(target, display: true)
        } completionHandler: {
            Task { @MainActor in completion() }
        }
    }
}

@MainActor
private final class EdgePanel: NSPanel {
    var acceptsKeyboard = true
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { acceptsKeyboard }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
