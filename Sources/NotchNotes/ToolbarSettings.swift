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
    init(preferences: ToolbarPreferences, textPreferences: DocumentTextPreferences) {
        let window = SettingsWindow(
            contentRect: NSRect(origin: .zero, size: SettingsContentView.contentSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Настройки NotchNotes"
        window.isReleasedWhenClosed = false
        let content = SettingsContentView(preferences: preferences, textPreferences: textPreferences)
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
    static let contentSize = NSSize(width: 380, height: 304)
    let previewToggle = NSButton(checkboxWithTitle: "Просмотр Markdown", target: nil, action: nil)
    let collapseToggle = NSButton(checkboxWithTitle: "Скрыть заметки", target: nil, action: nil)
    let hapticToggle = NSButton(checkboxWithTitle: "Тактильный отклик", target: nil, action: nil)
    let fontSizeLabel = NSTextField(labelWithString: "Размер текста")
    let fontSizeSlider: NSSlider = FontSizeSlider(value: Double(DocumentTextPreferences.defaultPointSize),
                                                minValue: Double(DocumentTextPreferences.range.lowerBound),
                                                maxValue: Double(DocumentTextPreferences.range.upperBound),
                                                target: nil, action: nil)
    let fontSizeValue = NSTextField(labelWithString: "")
    let resetFontSizeButton = NSButton(title: "Сбросить", target: nil, action: nil)

    private let preferences: ToolbarPreferences
    private let textPreferences: DocumentTextPreferences
    private var subscriptions: Set<AnyCancellable> = []

    init(preferences: ToolbarPreferences, textPreferences: DocumentTextPreferences) {
        self.preferences = preferences
        self.textPreferences = textPreferences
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
        fontSizeLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        fontSizeLabel.textColor = .labelColor
        fontSizeSlider.isContinuous = true
        fontSizeSlider.numberOfTickMarks = Int(DocumentTextPreferences.range.upperBound - DocumentTextPreferences.range.lowerBound) + 1
        fontSizeSlider.allowsTickMarkValuesOnly = false
        fontSizeSlider.altIncrementValue = 1
        fontSizeSlider.setAccessibilityLabel(fontSizeLabel.stringValue)
        fontSizeSlider.setAccessibilityHelp("Размер текста заметок от 12 до 32 пунктов. Изменения применяются сразу.")
        fontSizeSlider.toolTip = "Размер текста заметок от 12 до 32 пунктов"
        fontSizeValue.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        fontSizeValue.textColor = .labelColor
        fontSizeValue.alignment = .right
        resetFontSizeButton.bezelStyle = .rounded
        resetFontSizeButton.toolTip = "Вернуть размер текста 16 пунктов"
        resetFontSizeButton.setAccessibilityLabel("Сбросить размер текста")
        resetFontSizeButton.setAccessibilityHelp("Вернуть размер текста 16 пунктов")
        previewToggle.target = self
        previewToggle.action = #selector(togglePreview)
        collapseToggle.target = self
        collapseToggle.action = #selector(toggleCollapse)
        hapticToggle.target = self
        hapticToggle.action = #selector(toggleHaptics)
        fontSizeSlider.target = self
        fontSizeSlider.action = #selector(changeFontSize)
        resetFontSizeButton.target = self
        resetFontSizeButton.action = #selector(resetFontSize)
        previewToggle.nextKeyView = collapseToggle
        collapseToggle.nextKeyView = hapticToggle
        hapticToggle.nextKeyView = fontSizeSlider
        fontSizeSlider.nextKeyView = resetFontSizeButton
        resetFontSizeButton.nextKeyView = previewToggle

        for view in [heading, previewToggle, collapseToggle, interactionHeading, hapticToggle, hapticHelp,
                     fontSizeLabel, fontSizeSlider, fontSizeValue, resetFontSizeButton] {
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
            fontSizeLabel.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            fontSizeLabel.topAnchor.constraint(equalTo: hapticHelp.bottomAnchor, constant: 24),
            fontSizeSlider.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            fontSizeSlider.topAnchor.constraint(equalTo: fontSizeLabel.bottomAnchor, constant: 12),
            fontSizeSlider.trailingAnchor.constraint(equalTo: fontSizeValue.leadingAnchor, constant: -12),
            fontSizeSlider.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -20),
            fontSizeValue.centerYAnchor.constraint(equalTo: fontSizeSlider.centerYAnchor),
            fontSizeValue.widthAnchor.constraint(equalToConstant: 56),
            fontSizeValue.trailingAnchor.constraint(equalTo: resetFontSizeButton.leadingAnchor, constant: -12),
            resetFontSizeButton.centerYAnchor.constraint(equalTo: fontSizeSlider.centerYAnchor),
            resetFontSizeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24)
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
        textPreferences.$pointSize.sink { [weak self] size in
            self?.fontSizeSlider.doubleValue = Double(size)
            self?.fontSizeValue.stringValue = Double(size).formatted(.number.precision(.fractionLength(0...1))) + " пт"
            self?.resetFontSizeButton.isEnabled = size != DocumentTextPreferences.defaultPointSize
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

    @objc private func changeFontSize() {
        fontSizeSlider.doubleValue = fontSizeSlider.doubleValue.rounded()
        textPreferences.setPointSize(CGFloat(fontSizeSlider.doubleValue))
    }

    @objc private func resetFontSize() {
        textPreferences.reset()
    }
}

private final class FontSizeSlider: NSSlider {
    override func keyDown(with event: NSEvent) {
        guard isEnabled, event.modifierFlags.intersection([.command, .control]).isEmpty else {
            super.keyDown(with: event)
            return
        }
        switch event.keyCode {
        case 123, 125:
            _ = step(increasing: false)
        case 124, 126:
            _ = step(increasing: true)
        default:
            super.keyDown(with: event)
        }
    }

    override func accessibilityPerformIncrement() -> Bool { step(increasing: true) }
    override func accessibilityPerformDecrement() -> Bool { step(increasing: false) }

    private func step(increasing: Bool) -> Bool {
        guard isEnabled else { return false }
        let next = increasing ? floor(doubleValue) + 1 : ceil(doubleValue) - 1
        doubleValue = min(maxValue, max(minValue, next))
        return sendAction(action, to: target)
    }
}

private final class SettingsWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) {
        performClose(sender)
    }
}
