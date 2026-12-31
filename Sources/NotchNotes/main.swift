import AppKit
import Combine
import NotesCore
import NotesEditor

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: NotesStore!
    private var panel: PanelController!
    private var statusItem: NSStatusItem!
    private let toolbarPreferences = ToolbarPreferences()
    private var settingsWindowController: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        installApplicationMenu()
        let storagePath = ProcessInfo.processInfo.environment["NOTCHNOTES_DATA_FILE"]
        store = NotesStore(fileURL: storagePath.map { URL(fileURLWithPath: $0) })
        panel = PanelController(store: store, toolbarPreferences: toolbarPreferences)
        installStatusItem()
        panel.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        panel?.shutdown()
    }

    private func installApplicationMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let settings = appMenu.addItem(withTitle: "Настройки…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Закрыть NotchNotes", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        menu.addItem(appItem)

        let noteItem = NSMenuItem()
        let noteMenu = NSMenu(title: "Заметка")
        let newNote = noteMenu.addItem(withTitle: "Новая заметка", action: #selector(createNote), keyEquivalent: "n")
        newNote.target = self
        let preview = noteMenu.addItem(withTitle: "Редактирование / чтение", action: #selector(toggleMarkdownPreview), keyEquivalent: "m")
        preview.keyEquivalentModifierMask = [.command, .shift]
        preview.target = self
        let source = noteMenu.addItem(withTitle: "Показать / скрыть исходный Markdown", action: #selector(toggleMarkdownSource), keyEquivalent: "m")
        source.keyEquivalentModifierMask = [.command, .option]
        source.target = self
        noteMenu.addItem(withTitle: "Отметить задачу", action: #selector(MarkdownTextView.toggleCurrentTask(_:)), keyEquivalent: "\r")
        noteItem.submenu = noteMenu
        menu.addItem(noteItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Правка")
        editMenu.addItem(withTitle: "Отменить", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Повторить", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Вырезать", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Копировать", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Вставить", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Выбрать всё", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        menu.addItem(editItem)
        NSApp.mainMenu = menu
    }

    private func installStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "NotchNotes"
        statusItem.button?.toolTip = "Заметки у края экрана"
        let menu = NSMenu()
        let toggle = menu.addItem(withTitle: "Открыть / скрыть заметки", action: #selector(togglePanel), keyEquivalent: "")
        toggle.target = self
        let shortcut = menu.addItem(withTitle: "⌃⌥Пробел", action: nil, keyEquivalent: "")
        shortcut.isEnabled = false
        menu.addItem(.separator())
        let side = NSMenu(title: "Край экрана")
        for (title, action) in [("Справа", #selector(moveRight)), ("Слева", #selector(moveLeft))] {
            let item = side.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
        }
        let edgeItem = NSMenuItem(title: "Край экрана", action: nil, keyEquivalent: "")
        edgeItem.submenu = side
        menu.addItem(edgeItem)
        menu.addItem(.separator())
        let settings = menu.addItem(withTitle: "Настройки…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        let folder = menu.addItem(withTitle: "Показать файл заметок", action: #selector(revealStorage), keyEquivalent: "")
        folder.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Закрыть NotchNotes", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
    }

    @objc private func togglePanel() { panel.toggle() }
    @objc private func createNote() { panel.createNote() }
    @objc private func toggleMarkdownPreview() { panel.toggleMarkdownPreview() }
    @objc private func toggleMarkdownSource() { panel.toggleMarkdownSource() }
    @objc private func showSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(preferences: toolbarPreferences)
        }
        settingsWindowController?.show()
    }
    @objc private func moveRight() { panel.setEdge(.right) }
    @objc private func moveLeft() { panel.setEdge(.left) }
    @objc private func revealStorage() {
        do {
            if !FileManager.default.fileExists(atPath: store.fileURL.path), store.canWriteToDisk {
                try store.save()
            }
            NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
        } catch {
            panel.expand()
        }
    }
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let appDelegate = AppDelegate()
    application.delegate = appDelegate
    withExtendedLifetime(appDelegate) { application.run() }
}
