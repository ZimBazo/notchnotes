import AppKit
import SwiftUI

struct NotePicker: NSViewRepresentable {
    let title: String
    let isShowingNotes: Bool
    let action: () -> Void
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> NotePickerControl {
        NotePickerControl(frame: .zero)
    }

    func updateNSView(_ button: NotePickerControl, context: Context) {
        button.usesIncreasedContrast = contrast == .increased
        button.usesReducedMotion = reduceMotion
        button.isEnabled = isEnabled
        button.update(title: title, isShowingNotes: isShowingNotes, action: action)
    }
}

final class NotePickerControl: PanelControlButton {
    private var onToggle: (() -> Void)?
    private(set) var isShowingNotes = false
    var usesIncreasedContrast = false {
        didSet { if usesIncreasedContrast != oldValue { needsDisplay = true } }
    }
    var displayTitle = "" {
        didSet { titleLabel.stringValue = displayTitle }
    }

    private let titleLabel = NSTextField(labelWithString: "")
    private let chevron = NSImageView()
    private var hoverTrackingArea: NSTrackingArea?

    func update(title: String, isShowingNotes: Bool, action: @escaping () -> Void) {
        onToggle = action
        self.isShowingNotes = isShowingNotes
        displayTitle = isShowingNotes ? "Заметки" : title
        chevron.image = NSImage(systemSymbolName: isShowingNotes ? "chevron.up" : "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        toolTip = isShowingNotes ? "Вернуться к заметке" : "Выбрать заметку"
        setAccessibilityLabel(isShowingNotes ? "Вернуться к заметке: \(title)" : "Заметки. Выбрана: \(title)")
        setAccessibilityValue(isShowingNotes ? "Список открыт" : "Список закрыт")
        setAccessibilityExpanded(isShowingNotes)
        needsDisplay = true
    }

    override init(frame buttonFrame: NSRect) {
        super.init(frame: buttonFrame)
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(toggleNotes)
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

    override var acceptsFirstResponder: Bool { isEnabled }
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
        setHovered(true)
    }

    override func mouseExited(with event: NSEvent) {
        setHovered(false)
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if let window {
            setHovered(bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)), animated: false)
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

    override func drawAppearance(in bounds: NSRect) {
        let isPressed = cell?.isHighlighted == true
        let ink = NSColor(white: !isEnabled ? 0.40 : isPressed || isShowingNotes ? 1 : 0.65 + 0.35 * hoverAmount, alpha: 1)
        titleLabel.textColor = ink
        chevron.contentTintColor = ink
        NSColor(white: !isEnabled ? 0 : isPressed ? 0.18 : isShowingNotes ? 0.10 : 0.10 * hoverAmount, alpha: 1).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        let focused = isEnabled && window?.isKeyWindow == true && window?.firstResponder === self
        if focused || usesIncreasedContrast {
            NSColor(white: focused ? 1 : 0.65, alpha: 1).setStroke()
            let lineWidth: CGFloat = focused ? 2 : 1
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: lineWidth / 2, dy: lineWidth / 2), xRadius: 6, yRadius: 6)
            ring.lineWidth = lineWidth
            ring.stroke()
        }
    }

    @objc private func toggleNotes() { if isEnabled { onToggle?() } }

    override func keyDown(with event: NSEvent) {
        guard isEnabled else { return }
        if event.keyCode == 36 || event.keyCode == 76 {
            performClick(nil)
        } else {
            super.keyDown(with: event)
        }
    }
}
