import AppKit
import SwiftUI

struct NotePicker: NSViewRepresentable {
    let title: String
    let isShowingNotes: Bool
    let action: () -> Void

    func makeNSView(context: Context) -> NotePickerControl {
        NotePickerControl(frame: .zero)
    }

    func updateNSView(_ button: NotePickerControl, context: Context) {
        button.update(title: title, isShowingNotes: isShowingNotes, action: action)
    }
}

final class NotePickerControl: NSButton {
    private var onToggle: (() -> Void)?
    private(set) var isShowingNotes = false
    var displayTitle = "" {
        didSet { titleLabel.stringValue = displayTitle }
    }

    private let titleLabel = NSTextField(labelWithString: "")
    private let chevron = NSImageView()
    private var hoverTrackingArea: NSTrackingArea?
    private var isHovered = false

    func update(title: String, isShowingNotes: Bool, action: @escaping () -> Void) {
        onToggle = action
        self.isShowingNotes = isShowingNotes
        displayTitle = isShowingNotes ? "Заметки" : title
        chevron.image = NSImage(systemSymbolName: isShowingNotes ? "chevron.up" : "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        toolTip = isShowingNotes ? "Вернуться к заметке" : "Выбрать заметку"
        setAccessibilityLabel(isShowingNotes ? "Вернуться к заметке: \(title)" : "Заметки. Выбрана: \(title)")
        setAccessibilityValue(isShowingNotes ? "Список открыт" : "Список закрыт")
        needsDisplay = true
    }

    override init(frame buttonFrame: NSRect) {
        super.init(frame: buttonFrame)
        cell = NotePickerCell(textCell: "")
        isBordered = false
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(toggleNotes)
        focusRingType = .none
        toolTip = "Выбрать заметку"
        setContentHuggingPriority(.defaultLow, for: .horizontal)

        titleLabel.font = .systemFont(ofSize: 13, weight: .medium)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setAccessibilityElement(false)
        chevron.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        chevron.imageScaling = .scaleProportionallyDown
        chevron.setAccessibilityElement(false)

        for view in [titleLabel, chevron] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: chevron.leadingAnchor, constant: -10),
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 10),
            chevron.heightAnchor.constraint(equalToConstant: 12)
        ])
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 36)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func updateTrackingAreas() {
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let tracking = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(tracking)
        hoverTrackingArea = tracking
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if let window {
            isHovered = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
        }
        needsDisplay = true
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        needsDisplay = true
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        needsDisplay = true
        return accepted
    }

    override func draw(_ dirtyRect: NSRect) {
        drawAppearance(in: bounds)
    }

    fileprivate func drawAppearance(in bounds: NSRect) {
        let isPressed = cell?.isHighlighted == true
        let ink = NSColor(white: isPressed || isHovered ? 1 : 0.65, alpha: 1)
        titleLabel.textColor = ink
        chevron.contentTintColor = ink
        NSColor(white: isPressed ? 0.18 : isHovered ? 0.10 : 0, alpha: 1).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        if window?.isKeyWindow == true, window?.firstResponder === self {
            NSColor(white: 0.7, alpha: 1).setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
            ring.lineWidth = 1
            ring.stroke()
        }
    }

    @objc private func toggleNotes() { onToggle?() }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 {
            performClick(nil)
        } else {
            super.keyDown(with: event)
        }
    }
}

private final class NotePickerCell: NSButtonCell {
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        (controlView as? NotePickerControl)?.drawAppearance(in: cellFrame)
    }
}
