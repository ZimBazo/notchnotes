import AppKit
import NotesCore
import NotesEditor
import SwiftUI

struct NotesPanelView: View {
    @ObservedObject var store: NotesStore
    @ObservedObject var controller: PanelController
    @ObservedObject var toolbarPreferences: ToolbarPreferences
    @State private var noteToDelete: UUID?

    private let ink = Color(white: 0.92)
    private let secondaryInk = Color(white: 0.58)

    var body: some View {
        ZStack {
            EdgeSurface(edge: controller.edge).fill(.black)
            if controller.isExpanded {
                editorPanel
                    .padding(.horizontal, 28)
                    .padding(.vertical, 22)
            } else {
                Button(action: controller.expand) {
                    Capsule()
                        .fill(secondaryInk)
                        .frame(width: 2, height: 22)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Открыть заметки (⌃⌥Пробел)")
                .accessibilityLabel("Открыть заметки")
            }
        }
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
                             symbol: controller.isPreviewingMarkdown ? "pencil" : "eye") {
                    controller.toggleMarkdownPreview()
                }
                .accessibilityValue(controller.isPreviewingMarkdown ? "Просмотр" : "Редактирование")
            }

            actionButton(controller.isPinned ? "Открепить панель" : "Закрепить панель",
                         symbol: controller.isPinned ? "pin.fill" : "pin") {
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
            ZStack(alignment: .topLeading) {
                if store.selectedNote.body.isEmpty && !controller.isPreviewingMarkdown && !controller.isShowingNotes {
                    Text("Записать мысль…")
                        .font(.system(size: 16))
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
                    showsSource: controller.isShowingMarkdownSource
                )
                .opacity(controller.isPreviewingMarkdown || controller.isShowingNotes ? 0 : 1)
                .allowsHitTesting(!controller.isPreviewingMarkdown && !controller.isShowingNotes)
                .accessibilityHidden(controller.isPreviewingMarkdown || controller.isShowingNotes)
                .accessibilityLabel("Текст заметки")

                if controller.isShowingNotes {
                    NotesCollection(
                        notes: store.notes,
                        selectedNoteID: store.selectedNoteID,
                        focusRequest: controller.focusRequest,
                        onSelect: controller.showNote,
                        onDelete: { noteToDelete = $0 },
                        onTogglePin: store.togglePin,
                        onCancel: controller.closeNotes
                    )
                    .accessibilityLabel("Заметки")
                } else if controller.isPreviewingMarkdown {
                    if store.selectedNote.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("Заметка пока пуста. Нажмите ⇧⌘M, чтобы начать писать.")
                            .font(.system(size: 16))
                            .foregroundStyle(secondaryInk)
                            .padding(.top, 9)
                    } else {
                        MarkdownPreview(
                            source: bodyBinding(for: store.selectedNoteID),
                            noteID: store.selectedNoteID,
                            focusRequest: controller.focusRequest
                        )
                    }
                }
            }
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

    private func bodyBinding(for noteID: UUID) -> Binding<String> {
        Binding(
            get: { store.notes.first(where: { $0.id == noteID })?.body ?? "" },
            set: { store.updateBody($0, for: noteID) }
        )
    }

    private func actionButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 34, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(QuietButtonStyle())
        .help(title)
        .accessibilityLabel(title)
    }
}

private struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        QuietButtonAppearance(configuration: configuration)
    }
}

private struct QuietButtonAppearance: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isFocused) private var isFocused
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .foregroundStyle(Color(white: configuration.isPressed || isHovered ? 1 : 0.65))
            .background(Color(white: configuration.isPressed ? 0.18 : isHovered ? 0.10 : 0))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isFocused ? Color(white: 0.7) : .clear, lineWidth: 1)
            }
            .onHover { isHovered = $0 }
    }
}

private struct EdgeSurface: Shape {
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
    let showsSource: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = EditorScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay

        let editor = MarkdownTextView()
        editor.isEditable = isEditing
        editor.isSelectable = isEditing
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
        let becameEditable = isEditing && !coordinator.parent.isEditing
        coordinator.parent = self
        editor.isEditable = isEditing
        editor.isSelectable = isEditing
        editor.showsSource = showsSource
        if coordinator.noteID != noteID {
            editor.undoManager?.removeAllActions()
            editor.loadSource(text, resetSelection: true)
            editor.sizeToFit()
            editor.setSelectedRange(NSRange(location: 0, length: 0))
            editor.scrollToBeginningOfDocument(nil)
            coordinator.noteID = noteID
            if isEditing {
                DispatchQueue.main.async {
                    if editor.isEditable { editor.window?.makeFirstResponder(editor) }
                }
            }
        } else if editor.string != text, !editor.hasMarkedText() {
            editor.loadSource(text)
            editor.sizeToFit()
        }
        if coordinator.focusRequest != focusRequest || becameEditable {
            coordinator.focusRequest = focusRequest
            if isEditing {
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
