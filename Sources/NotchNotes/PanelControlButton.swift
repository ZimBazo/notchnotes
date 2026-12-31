import AppKit

/// Keeps custom appearances in the native button cell's tracking and focus lifecycle.
class PanelControlButton: NSButton {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        cell = PanelControlCell(textCell: "")
        isBordered = false
        focusRingType = .none
    }

    required init?(coder: NSCoder) { nil }

    override var isEnabled: Bool {
        didSet { if isEnabled != oldValue { needsDisplay = true } }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            center.removeObserver(self, name: name, object: nil)
            if let window {
                center.addObserver(self, selector: #selector(windowKeyStateDidChange), name: name, object: window)
            }
        }
        needsDisplay = true
    }

    @objc private func windowKeyStateDidChange(_ notification: Notification) {
        needsDisplay = true
    }

    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        drawAppearance(in: bounds)
    }

    func drawAppearance(in bounds: NSRect) {}
}

private final class PanelControlCell: NSButtonCell {
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        (controlView as? PanelControlButton)?.drawAppearance(in: cellFrame)
    }
}
