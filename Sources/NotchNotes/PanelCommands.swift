import AppKit

@MainActor
final class PanelCommands: NSObject, NSMenuItemValidation {
    enum Command: Int {
        case togglePanel, toggleNotes, togglePin, togglePreview, toggleSource
        case leftEdge, rightEdge, largerText, smallerText, resetText
        case toggleLargeWindow
    }

    private let controller: PanelController
    private let textPreferences: DocumentTextPreferences

    init(controller: PanelController, textPreferences: DocumentTextPreferences) {
        self.controller = controller
        self.textPreferences = textPreferences
    }

    func item(_ command: Command) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: #selector(performCommand(_:)), keyEquivalent: "")
        item.tag = command.rawValue
        item.target = self
        switch command {
        case .togglePanel:
            item.keyEquivalent = " "
            item.keyEquivalentModifierMask = [.control, .option]
        case .toggleNotes:
            item.keyEquivalent = "l"
            item.keyEquivalentModifierMask = [.command, .shift]
        case .togglePreview:
            item.keyEquivalent = "m"
            item.keyEquivalentModifierMask = [.command, .shift]
        case .toggleSource:
            item.keyEquivalent = "m"
            item.keyEquivalentModifierMask = [.command, .option]
        case .toggleLargeWindow:
            item.keyEquivalent = "f"
            item.keyEquivalentModifierMask = [.control, .command]
        case .largerText: item.keyEquivalent = "+"
        case .smallerText: item.keyEquivalent = "-"
        case .resetText: item.keyEquivalent = "0"
        default: break
        }
        item.isEnabled = validateMenuItem(item)
        return item
    }

    func edgeMenu() -> NSMenu {
        let menu = NSMenu(title: "Край экрана")
        menu.addItem(item(.rightEdge))
        menu.addItem(item(.leftEdge))
        return menu
    }

    func textSizeMenu() -> NSMenu {
        let menu = NSMenu(title: "Размер текста")
        for command in [Command.largerText, .smallerText, .resetText] { menu.addItem(item(command)) }
        return menu
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let command = Command(rawValue: item.tag) else { return false }
        let canPerform = controller.window?.attachedSheet == nil
        item.state = .off
        switch command {
        case .togglePanel:
            item.title = controller.window?.isMiniaturized == true ? "Показать заметки"
                : controller.isExpanded ? "Скрыть заметки" : "Открыть заметки"
        case .toggleNotes:
            item.title = controller.isShowingNotes ? "Вернуться к заметке" : "Показать список заметок"
        case .togglePin:
            item.title = "Закрепить панель"
            item.state = controller.isPinned ? .on : .off
            return canPerform && !controller.isLargeWindow
        case .togglePreview:
            item.title = controller.isPreviewingMarkdown ? "Редактировать заметку" : "Читать заметку"
        case .toggleSource:
            item.title = controller.isShowingMarkdownSource ? "Скрыть исходный Markdown" : "Показать исходный Markdown"
        case .leftEdge, .rightEdge:
            let edge: ScreenEdge = command == .leftEdge ? .left : .right
            item.title = edge == .left ? "Слева" : "Справа"
            item.state = controller.edge == edge ? .on : .off
            return canPerform && !controller.isLargeWindow
        case .toggleLargeWindow:
            item.title = controller.isLargeWindow ? "Вернуть к краю экрана" : "Развернуть в окно"
            return controller.canToggleLargeWindow
        case .largerText:
            item.title = "Увеличить текст"
            return canPerform && textPreferences.canIncrease
        case .smallerText:
            item.title = "Уменьшить текст"
            return canPerform && textPreferences.canDecrease
        case .resetText:
            item.title = "Обычный размер текста"
            return canPerform && textPreferences.pointSize != DocumentTextPreferences.defaultPointSize
        }
        return canPerform
    }

    @objc private func performCommand(_ item: NSMenuItem) {
        guard let command = Command(rawValue: item.tag), validateMenuItem(item) else { return }
        switch command {
        case .togglePanel: controller.toggle()
        case .toggleNotes:
            if !controller.isExpanded { controller.expand() }
            controller.toggleNotes()
        case .togglePin: controller.isPinned.toggle()
        case .togglePreview: controller.toggleMarkdownPreview()
        case .toggleSource: controller.toggleMarkdownSource()
        case .leftEdge: controller.setEdge(.left)
        case .rightEdge: controller.setEdge(.right)
        case .largerText: textPreferences.increase()
        case .smallerText: textPreferences.decrease()
        case .resetText: textPreferences.reset()
        case .toggleLargeWindow: controller.setLargeWindow(!controller.isLargeWindow)
        }
    }
}
