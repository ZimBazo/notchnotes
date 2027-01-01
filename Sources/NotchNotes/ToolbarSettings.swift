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
    @Published var usesHapticFeedback: Bool {
        didSet { defaults.set(usesHapticFeedback, forKey: Self.hapticFeedbackKey) }
    }

    private let defaults: UserDefaults
    private static let previewButtonKey = "toolbar.showsPreviewButton"
    private static let collapseButtonKey = "toolbar.showsCollapseButton"
    private static let hapticFeedbackKey = "interaction.usesHapticFeedback"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        showsPreviewButton = defaults.bool(forKey: Self.previewButtonKey)
        showsCollapseButton = defaults.bool(forKey: Self.collapseButtonKey)
        usesHapticFeedback = defaults.object(forKey: Self.hapticFeedbackKey) == nil
            || defaults.bool(forKey: Self.hapticFeedbackKey)
    }
}

@MainActor
final class SettingsWindowController: NSWindowController {
    init(preferences: ToolbarPreferences) {
        let window = SettingsWindow(
            contentRect: NSRect(origin: .zero, size: SettingsContentView.contentSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Настройки NotchNotes"
        window.isReleasedWhenClosed = false
        let content = SettingsContentView(preferences: preferences)
        window.contentView = content
        window.initialFirstResponder = content.previewToggle
        if !window.setFrameUsingName("NotchNotes.Settings") { window.center() }
        window.setContentSize(SettingsContentView.contentSize)
        window.setFrameAutosaveName("NotchNotes.Settings")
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
    static let contentSize = NSSize(width: 380, height: 244)
    let previewToggle = NSButton(checkboxWithTitle: "Просмотр Markdown", target: nil, action: nil)
    let collapseToggle = NSButton(checkboxWithTitle: "Скрыть заметки", target: nil, action: nil)
    let hapticToggle = NSButton(checkboxWithTitle: "Тактильный отклик", target: nil, action: nil)

    private let preferences: ToolbarPreferences
    private var subscriptions: Set<AnyCancellable> = []

    init(preferences: ToolbarPreferences) {
        self.preferences = preferences
        super.init(frame: NSRect(origin: .zero, size: Self.contentSize))
        let heading = NSTextField(labelWithString: "Кнопки панели")
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        heading.textColor = .labelColor
        let interactionHeading = NSTextField(labelWithString: "Взаимодействие")
        interactionHeading.font = .systemFont(ofSize: 13, weight: .semibold)
        interactionHeading.textColor = .labelColor
        let hapticHelp = NSTextField(wrappingLabelWithString: "На трекпаде с поддержкой Force Touch.")
        hapticHelp.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hapticHelp.textColor = .secondaryLabelColor
        for button in [previewToggle, collapseToggle, hapticToggle] {
            button.font = .systemFont(ofSize: NSFont.systemFontSize)
        }
        previewToggle.toolTip = "Показывать кнопку просмотра Markdown в панели"
        collapseToggle.toolTip = "Показывать кнопку скрытия панели"
        hapticToggle.toolTip = "Отклик при фиксации панели и достижении границ размера"
        hapticToggle.setAccessibilityHelp("На трекпаде с поддержкой Force Touch")
        previewToggle.target = self
        previewToggle.action = #selector(togglePreview)
        collapseToggle.target = self
        collapseToggle.action = #selector(toggleCollapse)
        hapticToggle.target = self
        hapticToggle.action = #selector(toggleHaptics)
        previewToggle.nextKeyView = collapseToggle
        collapseToggle.nextKeyView = hapticToggle
        hapticToggle.nextKeyView = previewToggle

        for view in [heading, previewToggle, collapseToggle, interactionHeading, hapticToggle, hapticHelp] {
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
            collapseToggle.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24),
            interactionHeading.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            interactionHeading.topAnchor.constraint(equalTo: collapseToggle.bottomAnchor, constant: 24),
            hapticToggle.leadingAnchor.constraint(equalTo: previewToggle.leadingAnchor),
            hapticToggle.topAnchor.constraint(equalTo: interactionHeading.bottomAnchor, constant: 14),
            hapticToggle.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24),
            hapticHelp.leadingAnchor.constraint(equalTo: hapticToggle.leadingAnchor, constant: 20),
            hapticHelp.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24),
            hapticHelp.topAnchor.constraint(equalTo: hapticToggle.bottomAnchor, constant: 4),
            hapticHelp.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -20)
        ])

        preferences.$showsPreviewButton.sink { [weak self] value in
            self?.previewToggle.state = value ? .on : .off
        }.store(in: &subscriptions)
        preferences.$showsCollapseButton.sink { [weak self] value in
            self?.collapseToggle.state = value ? .on : .off
        }.store(in: &subscriptions)
        preferences.$usesHapticFeedback.sink { [weak self] value in
            self?.hapticToggle.state = value ? .on : .off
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

    @objc private func toggleHaptics() {
        preferences.usesHapticFeedback = hapticToggle.state == .on
    }
}

private final class SettingsWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) {
        performClose(sender)
    }
}
