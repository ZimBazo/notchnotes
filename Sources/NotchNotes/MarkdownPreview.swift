import AppKit
import NotesCore
import SwiftUI

struct MarkdownPreview: NSViewRepresentable {
    @Binding var source: String
    let noteID: UUID
    let focusRequest: UUID
    var bodyFontSize: CGFloat = 16
    var isSuspendedForGesture = false
    @Environment(\.isEnabled) private var isEnabled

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
        textView.isInteractionEnabled = isEnabled && !isSuspendedForGesture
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
        let resumesAfterGesture = coordinator.parent.isSuspendedForGesture && !isSuspendedForGesture
        let canInteract = isEnabled && !isSuspendedForGesture
        let becameEnabled = canInteract && !textView.isInteractionEnabled
        coordinator.parent = self
        coordinator.isEnabled = canInteract
        textView.isInteractionEnabled = canInteract
        let noteChanged = coordinator.noteID != noteID
        if coordinator.source != source || noteChanged || coordinator.bodyFontSize != bodyFontSize {
            let selection = textView.selectedRange()
            textView.bodyFontSize = bodyFontSize
            textView.show(MarkdownRenderer.render(source, bodyFontSize: bodyFontSize))
            textView.sizeToFit()
            coordinator.source = source
            coordinator.noteID = noteID
            coordinator.bodyFontSize = bodyFontSize
            if noteChanged {
                textView.setSelectedRange(NSRange(location: 0, length: 0))
                textView.scrollToBeginningOfDocument(nil)
            } else {
                let length = (textView.string as NSString).length
                textView.setSelectedRange(NSRange(location: min(selection.location, length),
                                                  length: min(selection.length, max(0, length - selection.location))))
            }
        }
        if coordinator.focusRequest != focusRequest || (becameEnabled && !resumesAfterGesture) {
            coordinator.focusRequest = focusRequest
            if canInteract {
                DispatchQueue.main.async {
                    if textView.isInteractionEnabled { textView.window?.makeFirstResponder(textView) }
                }
            }
        }
    }

    final class Coordinator {
        var parent: MarkdownPreview
        var source: String?
        var noteID: UUID?
        var focusRequest: UUID?
        var bodyFontSize: CGFloat?
        var isEnabled = false

        init(_ parent: MarkdownPreview) { self.parent = parent }

        func toggleTask(at location: Int) {
            guard isEnabled,
                  let changed = MarkdownDocument(parent.source).togglingTask(atUTF16Offset: location) else { return }
            parent.source = changed
        }
    }
}

private final class TaskPreviewTextView: NSTextView {
    var onToggleTask: ((Int) -> Void)?
    var bodyFontSize: CGFloat = 16
    var isInteractionEnabled = true {
        didSet {
            isSelectable = isInteractionEnabled
            for control in taskControls { control.button.isEnabled = isInteractionEnabled }
        }
    }
    private var taskControls: [(range: NSRange, button: NSButton)] = []

    override var acceptsFirstResponder: Bool { isInteractionEnabled && super.acceptsFirstResponder }
    override var canBecomeKeyView: Bool { isInteractionEnabled && super.canBecomeKeyView }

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
            button.isEnabled = isInteractionEnabled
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
            let controlSize = max(20, 22 * bodyFontSize / 16)
            control.button.controlSize = bodyFontSize >= 24 ? .large : .regular
            control.button.frame = NSRect(
                x: textContainerOrigin.x + glyphRect.minX - 1,
                y: textContainerOrigin.y + lineRect.minY + max(0, (lineRect.height - controlSize) / 2),
                width: controlSize, height: controlSize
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
        guard isInteractionEnabled, sender.isEnabled else { return }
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
