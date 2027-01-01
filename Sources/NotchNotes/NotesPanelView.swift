import AppKit
import NotesCore
import NotesEditor
import SwiftUI

struct NotesPanelView: View {
    @ObservedObject var store: NotesStore
    @ObservedObject var controller: PanelController
    @ObservedObject var toolbarPreferences: ToolbarPreferences
    @ObservedObject private var textPreferences: DocumentTextPreferences
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var noteToDelete: UUID?

    private let ink = Color(white: 0.92)
    private let secondaryInk = Color(white: 0.58)

    init(store: NotesStore, controller: PanelController, toolbarPreferences: ToolbarPreferences) {
        self.store = store
        self.controller = controller
        self.toolbarPreferences = toolbarPreferences
        textPreferences = controller.textPreferences
    }

    var body: some View {
        EdgeSurface(edge: controller.edge)
            .fill(.black)
            .overlay {
                if contrast == .increased {
                    EdgeSurface(edge: controller.edge)
                        .stroke(Color(white: 0.72), lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            // Keep the toolbar and text start inside the growing surface rather than
            // revealing the middle of a full-size editor centered behind a small window.
            .overlay(alignment: .topLeading) {
                editorPanel
                    .frame(maxWidth: controller.isEnlarged ? 900 : .infinity)
                    .padding(.horizontal, controller.isEnlarged ? 32 : 28)
                    .padding(.vertical, 22)
                    .frame(width: controller.contentSize.width, height: controller.contentSize.height)
                    .opacity(controller.contentOpacity)
                    .disabled(!controller.isExpanded || controller.isPullingPanel || controller.isChangingPanelSize)
                    .allowsHitTesting(controller.isExpanded && !controller.isPullingPanel && !controller.isChangingPanelSize)
                    .accessibilityHidden(!controller.isExpanded || controller.isPullingPanel || controller.isChangingPanelSize)
            }
            .overlay {
                if controller.showsCollapsedTab {
                    CollapsedTab(edge: controller.edge, action: controller.expand,
                                 onBeginPull: controller.beginPanelPull,
                                 onPull: controller.updatePanelPull,
                                 onEndPull: { controller.endPanelPull($0, velocity: $1) })
                }
            }
            .overlay(alignment: controller.edge == .right ? .leading : .trailing) {
                if (controller.isExpanded || controller.isTransitioning) && !controller.showsCollapsedTab {
                    PanelPullHandle(onCollapse: controller.collapse,
                                    onBegin: controller.beginPanelPull,
                                    onChange: controller.updatePanelPull,
                                    onEnd: { controller.endPanelPull($0, velocity: $1) })
                        .frame(width: 16, height: 64)
                        .disabled(!controller.isExpanded && !controller.isTransitioning)
                }
            }
        .clipShape(EdgeSurface(edge: controller.edge))
        .foregroundStyle(ink)
        .preferredColorScheme(.dark)
        .confirmationDialog("Удалить заметку?", isPresented: Binding(
            get: { noteToDelete != nil },
            set: { if !$0 { noteToDelete = nil } }
        ), titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                if let id = noteToDelete { store.deleteNote(id) }
                noteToDelete = nil
            }
            Button("Отмена", role: .cancel) { noteToDelete = nil }
        } message: {
            Text("Текст этой заметки будет удалён с Mac.")
        }
    }

    var toolbar: some View {
        HStack(spacing: 2) {
            NotePicker(
                title: store.selectedNote.title,
                isShowingNotes: controller.isShowingNotes,
                action: controller.toggleNotes
            )
            .frame(maxWidth: .infinity)
            .frame(height: 36)

            actionButton("Новая заметка", symbol: "plus") {
                controller.createNote()
            }

            if toolbarPreferences.showsPreviewButton {
                actionButton(controller.isPreviewingMarkdown ? "Редактировать Markdown (⇧⌘M)" : "Просмотр Markdown (⇧⌘M)",
                             symbol: controller.isPreviewingMarkdown ? "pencil" : "eye",
                             isSelected: controller.isPreviewingMarkdown) {
                    controller.toggleMarkdownPreview()
                }
                .accessibilityValue(controller.isPreviewingMarkdown ? "Просмотр" : "Редактирование")
            }

            if controller.isEnlarged {
                actionButton("Обычный размер панели (⌃⌘F)", symbol: "arrow.down.right.and.arrow.up.left") {
                    controller.setEnlargedPanel(false)
                }
                .disabled(!controller.canToggleEnlargedPanel)
            }

            actionButton(controller.isPinned ? "Открепить панель" : "Закрепить панель",
                         symbol: controller.isPinned ? "pin.fill" : "pin",
                         isSelected: controller.isPinned) {
                controller.isPinned.toggle()
            }
            .accessibilityValue(controller.isPinned ? "Закреплена" : "Не закреплена")

            if toolbarPreferences.showsCollapseButton {
                actionButton("Скрыть заметки", symbol: controller.edge == .right ? "chevron.right" : "chevron.left") {
                    controller.collapse()
                }
            }
        }
    }

    var editorPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            toolbar
            PanelSwipeContent(
                controller: controller,
                document: documentContent,
                collection: NotesCollection(
                    notes: store.notes,
                    selectedNoteID: store.selectedNoteID,
                    focusRequest: controller.focusRequest,
                    onSelect: controller.showNote,
                    onDelete: { noteToDelete = $0 },
                    onTogglePin: store.togglePin,
                    onCancel: controller.closeNotes,
                    bodyFontSize: textPreferences.pointSize
                )
                .accessibilityLabel("Заметки")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let message = store.errorMessage {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(message)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        if store.canWriteToDisk {
                            Button("Повторить сохранение") { try? store.save() }
                        } else {
                            Text("Изменения сейчас остаются только в памяти. Скопируйте текст перед закрытием.")
                        }
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(ink)
                .padding(.top, 8)
                .frame(maxHeight: 130)
            } else if let message = controller.shortcutError {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(secondaryInk)
            }
        }
    }

    private var documentContent: some View {
        ZStack(alignment: .topLeading) {
            if store.selectedNote.body.isEmpty && !controller.isPreviewingMarkdown {
                Text("Записать мысль…")
                    .font(.system(size: textPreferences.pointSize))
                    .foregroundStyle(secondaryInk)
                    .padding(.top, 9)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            LiveMarkdownEditor(
                text: bodyBinding(for: store.selectedNoteID),
                noteID: store.selectedNoteID,
                focusRequest: controller.focusRequest,
                isEditing: !controller.isPreviewingMarkdown && !controller.isShowingNotes,
                isSuspendedForGesture: controller.isSwipingNotes || controller.isPullingPanel || controller.isChangingPanelSize,
                showsSource: controller.isShowingMarkdownSource,
                bodyFontSize: textPreferences.pointSize
            )
            .opacity(controller.isPreviewingMarkdown ? 0 : 1)
            .allowsHitTesting(!controller.isPreviewingMarkdown && !controller.isShowingNotes && !controller.isSwipingNotes)
            .accessibilityHidden(controller.isPreviewingMarkdown || controller.isShowingNotes || controller.isSwipingNotes)
            .accessibilityLabel("Текст заметки")

            if controller.isPreviewingMarkdown {
                if store.selectedNote.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Заметка пока пуста. Нажмите ⇧⌘M, чтобы начать писать.")
                        .font(.system(size: textPreferences.pointSize))
                        .foregroundStyle(secondaryInk)
                        .padding(.top, 9)
                } else {
                    MarkdownPreview(
                        source: bodyBinding(for: store.selectedNoteID),
                        noteID: store.selectedNoteID,
                        focusRequest: controller.focusRequest,
                        bodyFontSize: textPreferences.pointSize,
                        isSuspendedForGesture: controller.isSwipingNotes || controller.isPullingPanel || controller.isChangingPanelSize
                    )
                }
            }
        }
    }

    private func bodyBinding(for noteID: UUID) -> Binding<String> {
        Binding(
            get: { store.notes.first(where: { $0.id == noteID })?.body ?? "" },
            set: { store.updateBody($0, for: noteID) }
        )
    }

    private func actionButton(_ title: String, symbol: String, isSelected: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 34, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(QuietButtonStyle(isSelected: isSelected))
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct QuietButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        QuietButtonAppearance(configuration: configuration, isSelected: isSelected)
    }
}

private struct QuietButtonAppearance: View {
    let configuration: ButtonStyleConfiguration
    let isSelected: Bool
    @Environment(\.isFocused) private var isFocused
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlActiveState) private var activeState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var isHovered = false

    var body: some View {
        let showsFocus = isEnabled && isFocused && activeState == .key
        configuration.label
            .foregroundStyle(Color(white: !isEnabled ? 0.40 : configuration.isPressed || isHovered || isSelected ? 1 : 0.65))
            .background(Color(white: !isEnabled ? 0 : configuration.isPressed ? 0.18 : isHovered || isSelected ? 0.10 : 0))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(showsFocus ? .white : contrast == .increased ? Color(white: 0.65) : .clear,
                                  lineWidth: showsFocus ? 2 : 1)
            }
            .onHover { hovered in
                withAnimation(reduceMotion ? nil : .timingCurve(0.20, 0, 0, 1, duration: MotionProfile.hover.duration)) {
                    isHovered = hovered
                }
            }
    }
}

struct EdgeSurface: Shape {
    let edge: ScreenEdge

    func path(in rect: CGRect) -> Path {
        let width = rect.width
        let height = rect.height
        let radius = min(28, width * 0.8, height * 0.22)
        let shoulder = min(12, width * 0.18)
        var path = Path()
        path.move(to: CGPoint(x: width, y: 0))
        path.addQuadCurve(to: CGPoint(x: width - shoulder, y: shoulder), control: CGPoint(x: width, y: shoulder))
        path.addLine(to: CGPoint(x: radius, y: shoulder))
        path.addQuadCurve(to: CGPoint(x: 0, y: shoulder + radius), control: CGPoint(x: 0, y: shoulder))
        path.addLine(to: CGPoint(x: 0, y: height - shoulder - radius))
        path.addQuadCurve(to: CGPoint(x: radius, y: height - shoulder), control: CGPoint(x: 0, y: height - shoulder))
        path.addLine(to: CGPoint(x: width - shoulder, y: height - shoulder))
        path.addQuadCurve(to: CGPoint(x: width, y: height), control: CGPoint(x: width, y: height - shoulder))
        path.closeSubpath()
        if edge == .left {
            return path.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: width, ty: 0))
        }
        return path
    }
}

private struct LiveMarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    let noteID: UUID
    let focusRequest: UUID
    let isEditing: Bool
    let isSuspendedForGesture: Bool
    let showsSource: Bool
    let bodyFontSize: CGFloat
    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = EditorScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay

        let editor = MarkdownTextView()
        editor.bodyFontSize = bodyFontSize
        editor.isEditable = isEditing && isEnabled && !isSuspendedForGesture
        editor.isSelectable = isEditing && isEnabled && !isSuspendedForGesture
        editor.showsSource = showsSource
        editor.onTextChange = { [weak coordinator = context.coordinator] value in
            coordinator?.parent.text = value
        }
        editor.loadSource(text)
        scroll.documentView = editor
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let editor = scroll.documentView as? MarkdownTextView else { return }
        let coordinator = context.coordinator
        let resumesAfterGesture = coordinator.parent.isSuspendedForGesture && !isSuspendedForGesture
        let canEdit = isEditing && isEnabled && !isSuspendedForGesture
        let becameEditable = canEdit && !coordinator.wasEditable
        coordinator.wasEditable = canEdit
        coordinator.parent = self
        editor.bodyFontSize = bodyFontSize
        editor.isEditable = canEdit
        editor.isSelectable = canEdit
        editor.showsSource = showsSource
        if coordinator.noteID != noteID {
            editor.undoManager?.removeAllActions()
            editor.loadSource(text, resetSelection: true)
            editor.sizeToFit()
            editor.setSelectedRange(NSRange(location: 0, length: 0))
            editor.scrollToBeginningOfDocument(nil)
            coordinator.noteID = noteID
            if canEdit {
                DispatchQueue.main.async {
                    if editor.isEditable { editor.window?.makeFirstResponder(editor) }
                }
            }
        } else if editor.string != text, !editor.hasMarkedText() {
            editor.loadSource(text)
            editor.sizeToFit()
        }
        if coordinator.focusRequest != focusRequest || (becameEditable && !resumesAfterGesture) {
            coordinator.focusRequest = focusRequest
            if canEdit {
                DispatchQueue.main.async {
                    if editor.isEditable { editor.window?.makeFirstResponder(editor) }
                }
            }
        }
    }

    final class Coordinator {
        var parent: LiveMarkdownEditor
        var noteID: UUID
        var focusRequest: UUID?
        var wasEditable = false

        init(_ parent: LiveMarkdownEditor) {
            self.parent = parent
            noteID = parent.noteID
        }

    }
}

private final class EditorScrollView: NSScrollView {
    override func layout() {
        super.layout()
        guard let editor = documentView as? NSTextView else { return }
        let viewport = contentSize
        editor.minSize = NSSize(width: 0, height: viewport.height)
        if editor.frame.width != viewport.width || editor.frame.height < viewport.height {
            editor.setFrameSize(NSSize(width: viewport.width, height: max(viewport.height, editor.frame.height)))
        }
    }
}
