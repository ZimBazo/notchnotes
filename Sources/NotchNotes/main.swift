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
    private let textPreferences = DocumentTextPreferences()
    private var panelCommands: PanelCommands!
    private var settingsWindowController: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let storagePath = ProcessInfo.processInfo.environment["NOTCHNOTES_DATA_FILE"]
        store = NotesStore(fileURL: storagePath.map { URL(fileURLWithPath: $0) })
        panel = PanelController(store: store, toolbarPreferences: toolbarPreferences, textPreferences: textPreferences)
        panelCommands = PanelCommands(controller: panel, textPreferences: textPreferences)
        installApplicationMenu()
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

        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "Вид")
        for command in [PanelCommands.Command.togglePanel, .toggleNotes, .togglePin] {
            viewMenu.addItem(panelCommands.item(command))
        }
        viewMenu.addItem(.separator())
        for command in [PanelCommands.Command.togglePreview, .toggleSource] {
            viewMenu.addItem(panelCommands.item(command))
        }
        viewMenu.addItem(.separator())
        for command in [PanelCommands.Command.largerText, .smallerText, .resetText] {
            viewMenu.addItem(panelCommands.item(command))
        }
        viewMenu.addItem(.separator())
        viewMenu.addItem(panelCommands.item(.toggleEnlargedPanel))
        viewMenu.addItem(.separator())
        let edgeItem = NSMenuItem(title: "Край экрана", action: nil, keyEquivalent: "")
        edgeItem.submenu = panelCommands.edgeMenu()
        viewMenu.addItem(edgeItem)
        let sizeItem = NSMenuItem(title: "Размер панели", action: nil, keyEquivalent: "")
        sizeItem.submenu = PanelSizeMenu(controller: panel)
        viewMenu.addItem(sizeItem)
        viewItem.submenu = viewMenu
        menu.addItem(viewItem)
        NSApp.mainMenu = menu
    }

    private func installStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "NotchNotes"
        statusItem.button?.toolTip = "Заметки у края экрана"
        let menu = NSMenu()
        menu.addItem(panelCommands.item(.togglePanel))
        menu.addItem(panelCommands.item(.toggleNotes))
        menu.addItem(panelCommands.item(.togglePin))
        menu.addItem(.separator())
        let edgeItem = NSMenuItem(title: "Край экрана", action: nil, keyEquivalent: "")
        edgeItem.submenu = panelCommands.edgeMenu()
        menu.addItem(edgeItem)
        let sizeItem = NSMenuItem(title: "Размер панели", action: nil, keyEquivalent: "")
        sizeItem.submenu = PanelSizeMenu(controller: panel)
        menu.addItem(sizeItem)
        let textSizeItem = NSMenuItem(title: "Размер текста", action: nil, keyEquivalent: "")
        textSizeItem.submenu = panelCommands.textSizeMenu()
        menu.addItem(textSizeItem)
        menu.addItem(.separator())
        menu.addItem(panelCommands.item(.toggleEnlargedPanel))
        menu.addItem(.separator())
        let settings = menu.addItem(withTitle: "Настройки…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        let folder = menu.addItem(withTitle: "Показать файл заметок", action: #selector(revealStorage), keyEquivalent: "")
        folder.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Закрыть NotchNotes", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
    }

    @objc private func createNote() { panel.createNote() }
    @objc private func showSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(preferences: toolbarPreferences,
                                                                textPreferences: panel.textPreferences)
        }
        settingsWindowController?.show()
    }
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
