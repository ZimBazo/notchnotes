import AppKit

@MainActor
final class PanelSizeMenu: NSMenu, NSMenuItemValidation {
    private let controller: PanelController

    init(controller: PanelController, title: String = "Размер панели") {
        self.controller = controller
        super.init(title: title)
        for (title, action, key) in [
            ("Увеличить панель", #selector(increaseSize), "="),
            ("Уменьшить панель", #selector(decreaseSize), "-"),
            ("Сбросить размер панели", #selector(resetSize), "0")
        ] {
            let item = addItem(withTitle: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = [.command, .option]
            item.target = self
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("Use init(controller:title:)") }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        controller.window != nil && controller.window?.attachedSheet == nil && !controller.isChangingPanelSize
    }

    @objc private func increaseSize() { controller.adjustSize(by: 32) }
    @objc private func decreaseSize() { controller.adjustSize(by: -32) }
    @objc private func resetSize() { controller.resetSize() }
}
