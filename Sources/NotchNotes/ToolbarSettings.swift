import AppKit
import Combine

@MainActor
final class ToolbarPreferences: ObservableObject {
    @Published var showsPreviewButton: Bool {
        didSet { defaults.set(showsPreviewButton, forKey: Self.previewButtonKey) }
    }
    @Published var showsCollapseButton: Bool {
        didSet { defaults.set(showsCollapseButton, forKey: Self.collapseButtonKey) }
    }

    private let defaults: UserDefaults
    private static let previewButtonKey = "toolbar.showsPreviewButton"
    private static let collapseButtonKey = "toolbar.showsCollapseButton"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        showsPreviewButton = defaults.bool(forKey: Self.previewButtonKey)
        showsCollapseButton = defaults.bool(forKey: Self.collapseButtonKey)
    }
}

@MainActor
final class SettingsWindowController: NSWindowController {
    init(preferences: ToolbarPreferences) {
        let window = SettingsWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 140),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Настройки NotchNotes"
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        let content = SettingsContentView(preferences: preferences)
        window.contentView = content
        window.initialFirstResponder = content.previewToggle
        window.center()
        super.init(window: window)
    }

    required init?(coder: NSCoder) { nil }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}

@MainActor
final class SettingsContentView: NSView {
    let previewToggle = NSButton(checkboxWithTitle: "Просмотр Markdown", target: nil, action: nil)
    let collapseToggle = NSButton(checkboxWithTitle: "Скрыть заметки", target: nil, action: nil)

    private let preferences: ToolbarPreferences
    private var subscriptions: Set<AnyCancellable> = []

    init(preferences: ToolbarPreferences) {
        self.preferences = preferences
        super.init(frame: NSRect(x: 0, y: 0, width: 380, height: 140))
        let heading = NSTextField(labelWithString: "Кнопки панели")
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        let ink = NSColor(white: 0.92, alpha: 1)
        heading.textColor = ink
        for button in [previewToggle, collapseToggle] {
            button.contentTintColor = ink
            button.attributedTitle = NSAttributedString(string: button.title, attributes: [
                .font: NSFont.systemFont(ofSize: 13),
                .foregroundColor: ink
            ])
        }
        previewToggle.toolTip = "Показывать кнопку просмотра Markdown в панели"
        collapseToggle.toolTip = "Показывать кнопку скрытия панели"
        previewToggle.target = self
        previewToggle.action = #selector(togglePreview)
        collapseToggle.target = self
        collapseToggle.action = #selector(toggleCollapse)
        previewToggle.nextKeyView = collapseToggle
        collapseToggle.nextKeyView = previewToggle

        for view in [heading, previewToggle, collapseToggle] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heading.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            heading.topAnchor.constraint(equalTo: topAnchor, constant: 20),
            previewToggle.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            previewToggle.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 14),
            previewToggle.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24),
            collapseToggle.leadingAnchor.constraint(equalTo: previewToggle.leadingAnchor),
            collapseToggle.topAnchor.constraint(equalTo: previewToggle.bottomAnchor, constant: 10),
            collapseToggle.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24)
        ])

        preferences.$showsPreviewButton.sink { [weak self] value in
            self?.previewToggle.state = value ? .on : .off
        }.store(in: &subscriptions)
        preferences.$showsCollapseButton.sink { [weak self] value in
            self?.collapseToggle.state = value ? .on : .off
        }.store(in: &subscriptions)
    }

    required init?(coder: NSCoder) { nil }

    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
    }

    @objc private func togglePreview() {
        preferences.showsPreviewButton = previewToggle.state == .on
    }

    @objc private func toggleCollapse() {
        preferences.showsCollapseButton = collapseToggle.state == .on
    }
}

private final class SettingsWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) {
        performClose(sender)
    }
}
