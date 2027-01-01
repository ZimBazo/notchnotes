import AppKit

/// Keeps custom appearances in the native button cell's tracking and focus lifecycle.
class PanelControlButton: NSButton {
    private(set) var isHovered = false
    private(set) var hoverAmount: CGFloat = 0
    var usesReducedMotion = false {
        didSet {
            if usesReducedMotion != oldValue { resolveHover() }
        }
    }
    private var hoverAnimation: PanelMotion?
    private var hoverID: UUID?
    private var wasPressed = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        cell = PanelControlCell(textCell: "")
        isBordered = false
        focusRingType = .none
    }

    required init?(coder: NSCoder) { nil }

    override var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            if !isEnabled { isHovered = false }
            resolveHover()
            needsDisplay = true
        }
    }

    func setHovered(_ hovered: Bool, animated: Bool = true) {
        let hovered = hovered && isEnabled && !isHiddenOrHasHiddenAncestor
        guard hovered != isHovered else {
            if !animated { resolveHover() }
            return
        }
        isHovered = hovered
        cancelHoverAnimation()
        let target: CGFloat = hovered ? 1 : 0
        guard animated, window != nil, !usesReducedMotion,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              cell?.isHighlighted != true, hoverAmount != target else {
            setHoverAmount(target)
            return
        }
        let start = hoverAmount
        let id = UUID()
        hoverID = id
        hoverAnimation = PanelMotion.animate(profile: .hover, update: { [weak self] progress in
            guard let self, self.hoverID == id else { return }
            self.setHoverAmount(start + (target - start) * progress)
        }, completion: { [weak self] in
            guard let self, self.hoverID == id else { return }
            self.hoverID = nil
            self.hoverAnimation = nil
            self.setHoverAmount(target)
        })
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window { setHovered(false, animated: false) }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidHide() {
        super.viewDidHide()
        setHovered(false, animated: false)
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
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceCenter.removeObserver(self, name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        if window != nil {
            workspaceCenter.addObserver(self, selector: #selector(accessibilityOptionsDidChange),
                                        name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        }
        needsDisplay = true
    }

    @objc private func accessibilityOptionsDidChange(_ notification: Notification) {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { resolveHover() }
    }

    @objc private func windowKeyStateDidChange(_ notification: Notification) {
        needsDisplay = true
    }

    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        wasPressed = flag
        resolveHover()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        drawControlAppearance(in: bounds)
    }

    fileprivate func drawControlAppearance(in bounds: NSRect) {
        // AppKit can highlight the native cell directly while tracking a press.
        let pressed = cell?.isHighlighted == true
        if pressed != wasPressed {
            wasPressed = pressed
            resolveHover()
        }
        drawAppearance(in: bounds)
    }

    private func cancelHoverAnimation() {
        hoverID = nil
        hoverAnimation?.cancel()
        hoverAnimation = nil
    }

    private func resolveHover() {
        cancelHoverAnimation()
        setHoverAmount(isEnabled && isHovered ? 1 : 0)
    }

    private func setHoverAmount(_ amount: CGFloat) {
        guard hoverAmount != amount else { return }
        hoverAmount = amount
        needsDisplay = true
        hoverAppearanceDidChange()
    }

    func hoverAppearanceDidChange() {}
    func drawAppearance(in bounds: NSRect) {}
}

private final class PanelControlCell: NSButtonCell {
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        (controlView as? PanelControlButton)?.drawControlAppearance(in: cellFrame)
    }
}
