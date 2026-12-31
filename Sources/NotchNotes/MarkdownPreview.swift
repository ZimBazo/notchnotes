import AppKit
import NotesCore
import SwiftUI

struct MarkdownPreview: NSViewRepresentable {
    @Binding var source: String
    let noteID: UUID
    let focusRequest: UUID

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = PreviewScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay

        let textView = TaskPreviewTextView(frame: .zero)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainerInset = NSSize(width: 0, height: 8)
        textView.textContainer?.containerSize = NSSize(width: 300, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 0
        textView.selectedTextAttributes = [
            .backgroundColor: NSColor(white: 0.25, alpha: 1),
            .foregroundColor: NSColor.white
        ]
        textView.linkTextAttributes = [
            .foregroundColor: NSColor(white: 0.92, alpha: 1),
            .underlineStyle: NSUnderlineStyle.single.rawValue
        ]
        textView.setAccessibilityLabel("Просмотр Markdown")
        textView.onToggleTask = { [weak coordinator = context.coordinator] location in
            coordinator?.toggleTask(at: location)
        }
        scroll.documentView = textView
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? TaskPreviewTextView else { return }
        let coordinator = context.coordinator
        coordinator.parent = self
        let noteChanged = coordinator.noteID != noteID
        if coordinator.source != source || noteChanged {
            textView.show(MarkdownRenderer.render(source))
            textView.sizeToFit()
            coordinator.source = source
            coordinator.noteID = noteID
            if noteChanged {
                textView.setSelectedRange(NSRange(location: 0, length: 0))
                textView.scrollToBeginningOfDocument(nil)
            }
        }
        if coordinator.focusRequest != focusRequest {
            coordinator.focusRequest = focusRequest
            DispatchQueue.main.async { textView.window?.makeFirstResponder(textView) }
        }
    }

    final class Coordinator {
        var parent: MarkdownPreview
        var source: String?
        var noteID: UUID?
        var focusRequest: UUID?

        init(_ parent: MarkdownPreview) { self.parent = parent }

        func toggleTask(at location: Int) {
            guard let changed = MarkdownDocument(parent.source).togglingTask(atUTF16Offset: location) else { return }
            parent.source = changed
        }
    }
}

private final class TaskPreviewTextView: NSTextView {
    var onToggleTask: ((Int) -> Void)?
    private var taskControls: [(range: NSRange, button: NSButton)] = []

    func show(_ rendered: NSAttributedString) {
        var availableButtons = Dictionary(uniqueKeysWithValues: taskControls.map { ($0.button.tag, $0.button) })
        var updatedControls: [(range: NSRange, button: NSButton)] = []
        textStorage?.setAttributedString(rendered)
        rendered.enumerateAttribute(.markdownTaskSourceLocation,
                                    in: NSRange(location: 0, length: rendered.length)) { value, range, _ in
            guard let location = value as? Int else { return }
            let checked = rendered.attribute(.markdownTaskChecked, at: range.location, effectiveRange: nil) as? Bool ?? false
            let label = rendered.attribute(.markdownTaskLabel, at: range.location, effectiveRange: nil) as? String ?? ""
            let button: NSButton
            if let existing = availableButtons.removeValue(forKey: location) {
                button = existing
            } else {
                button = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggleTask(_:)))
                button.controlSize = .small
                button.contentTintColor = NSColor(white: 0.92, alpha: 1)
                addSubview(button)
            }
            button.tag = location
            button.state = checked ? .on : .off
            button.setAccessibilityLabel(label.isEmpty ? "Задача без текста" : label)
            button.setAccessibilityHelp(checked ? "Снять отметку задачи" : "Отметить задачу")
            updatedControls.append((range, button))
            textStorage?.addAttribute(.foregroundColor, value: NSColor.clear, range: range)
        }
        availableButtons.values.forEach { $0.removeFromSuperview() }
        taskControls = updatedControls
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard let layoutManager, let textContainer else { return }
        layoutManager.ensureLayout(for: textContainer)
        for control in taskControls {
            let glyphs = layoutManager.glyphRange(forCharacterRange: control.range, actualCharacterRange: nil)
            guard glyphs.length > 0 else { continue }
            let glyphRect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            let lineRect = layoutManager.lineFragmentUsedRect(forGlyphAt: glyphs.location, effectiveRange: nil)
            control.button.frame = NSRect(
                x: textContainerOrigin.x + glyphRect.minX - 1,
                y: textContainerOrigin.y + lineRect.minY + max(0, (lineRect.height - 18) / 2),
                width: 18, height: 18
            )
        }
    }

    override func accessibilityChildren() -> [Any]? {
        let existing = super.accessibilityChildren() ?? []
        let missingButtons = taskControls.map(\.button).filter { button in
            !existing.contains { ($0 as AnyObject) === button }
        }
        return existing + missingButtons
    }

    @objc private func toggleTask(_ sender: NSButton) {
        onToggleTask?(sender.tag)
    }
}

private final class PreviewScrollView: NSScrollView {
    override func layout() {
        super.layout()
        guard let textView = documentView as? NSTextView else { return }
        let viewport = contentSize
        textView.minSize = NSSize(width: 0, height: viewport.height)
        if textView.frame.width != viewport.width || textView.frame.height < viewport.height {
            textView.setFrameSize(NSSize(width: viewport.width, height: max(viewport.height, textView.frame.height)))
        }
    }
}
