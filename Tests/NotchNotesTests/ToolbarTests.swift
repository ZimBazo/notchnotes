import AppKit
import NotesCore
import SwiftUI
import XCTest
@testable import NotchNotes

@MainActor
final class ToolbarTests: XCTestCase {
    func testOptionalButtonsStartHiddenAndPersistIndependently() throws {
        let suite = "NotchNotes.ToolbarTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = ToolbarPreferences(defaults: defaults)
        XCTAssertFalse(preferences.showsPreviewButton)
        XCTAssertFalse(preferences.showsCollapseButton)

        preferences.showsPreviewButton = true
        var restored = ToolbarPreferences(defaults: defaults)
        XCTAssertTrue(restored.showsPreviewButton)
        XCTAssertFalse(restored.showsCollapseButton)

        preferences.showsCollapseButton = true
        preferences.showsPreviewButton = false
        restored = ToolbarPreferences(defaults: defaults)
        XCTAssertFalse(restored.showsPreviewButton)
        XCTAssertTrue(restored.showsCollapseButton)

        preferences.showsCollapseButton = false
        restored = ToolbarPreferences(defaults: defaults)
        XCTAssertFalse(restored.showsPreviewButton)
        XCTAssertFalse(restored.showsCollapseButton)
    }

    func testSettingsCheckboxClicksPersistWithoutShowingWindow() throws {
        prepareApp()
        let suite = "NotchNotes.SettingsActionTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = ToolbarPreferences(defaults: defaults)
        let controller = SettingsWindowController(preferences: preferences,
                                                  textPreferences: DocumentTextPreferences(defaults: defaults))
        let window = try XCTUnwrap(controller.window)
        defer { window.close() }
        let content = try XCTUnwrap(window.contentView as? SettingsContentView)
        XCTAssertNil(window.appearance)
        _ = try bitmap(content)
        XCTAssertEqual(content.previewToggle.state, .off)
        XCTAssertEqual(content.collapseToggle.state, .off)
        XCTAssertFalse(window.isVisible)

        content.previewToggle.performClick(nil)
        XCTAssertTrue(preferences.showsPreviewButton)
        XCTAssertFalse(preferences.showsCollapseButton)
        XCTAssertEqual(content.previewToggle.state, .on)
        XCTAssertTrue(ToolbarPreferences(defaults: defaults).showsPreviewButton)
        XCTAssertFalse(window.isVisible)

        content.collapseToggle.performClick(nil)
        XCTAssertTrue(preferences.showsPreviewButton)
        XCTAssertTrue(preferences.showsCollapseButton)
        XCTAssertEqual(content.collapseToggle.state, .on)
        XCTAssertTrue(ToolbarPreferences(defaults: defaults).showsCollapseButton)
        XCTAssertFalse(window.isVisible)

        content.previewToggle.performClick(nil)
        XCTAssertFalse(preferences.showsPreviewButton)
        XCTAssertTrue(preferences.showsCollapseButton)
        XCTAssertFalse(window.isVisible)
        content.collapseToggle.performClick(nil)
        XCTAssertFalse(preferences.showsPreviewButton)
        XCTAssertFalse(preferences.showsCollapseButton)
        let restored = ToolbarPreferences(defaults: defaults)
        XCTAssertFalse(restored.showsPreviewButton)
        XCTAssertFalse(restored.showsCollapseButton)
        XCTAssertFalse(window.isVisible)

        preferences.showsPreviewButton = true
        preferences.showsCollapseButton = true
        XCTAssertEqual(content.previewToggle.state, .on)
        XCTAssertEqual(content.collapseToggle.state, .on)
        preferences.showsPreviewButton = false
        preferences.showsCollapseButton = false
        XCTAssertEqual(content.previewToggle.state, .off)
        XCTAssertEqual(content.collapseToggle.state, .off)
        XCTAssertFalse(window.isVisible)
    }

    func testFontSizeSettingsActionsPersistResetAndFollowSharedPreference() throws {
        prepareApp()
        let suite = "NotchNotes.FontSizeSettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(18.5, forKey: "document.bodyFontSize")
        defaults.set(700, forKey: "panel.expandedWidth")
        let textPreferences = DocumentTextPreferences(defaults: defaults)
        let controller = SettingsWindowController(preferences: ToolbarPreferences(defaults: defaults),
                                                  textPreferences: textPreferences)
        let window = try XCTUnwrap(controller.window)
        defer { window.close() }
        let content = try XCTUnwrap(window.contentView as? SettingsContentView)
        XCTAssertEqual(content.fontSizeSlider.doubleValue, 18.5)
        XCTAssertEqual(textPreferences.pointSize, 18.5, "Opening Settings must retain an existing saved size")
        XCTAssertEqual(content.fontSizeSlider.minValue, 12)
        XCTAssertEqual(content.fontSizeSlider.maxValue, 32)
        XCTAssertTrue(content.fontSizeSlider.isContinuous)
        XCTAssertTrue(content.resetFontSizeButton.isEnabled)

        content.fontSizeSlider.doubleValue = 23.7
        XCTAssertTrue(content.fontSizeSlider.sendAction(content.fontSizeSlider.action, to: content.fontSizeSlider.target))
        XCTAssertEqual(textPreferences.pointSize, 24)
        XCTAssertEqual(content.fontSizeSlider.doubleValue, 24)
        XCTAssertEqual(content.fontSizeValue.stringValue, "24 пт")
        XCTAssertEqual(DocumentTextPreferences(defaults: defaults).pointSize, 24)

        let rightArrow = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                       windowNumber: window.windowNumber, context: nil,
                                                       characters: String(UnicodeScalar(NSRightArrowFunctionKey)!),
                                                       charactersIgnoringModifiers: String(UnicodeScalar(NSRightArrowFunctionKey)!),
                                                       isARepeat: false, keyCode: 124))
        content.fontSizeSlider.keyDown(with: rightArrow)
        XCTAssertEqual(textPreferences.pointSize, 25)
        let leftArrow = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                      windowNumber: window.windowNumber, context: nil,
                                                      characters: String(UnicodeScalar(NSLeftArrowFunctionKey)!),
                                                      charactersIgnoringModifiers: String(UnicodeScalar(NSLeftArrowFunctionKey)!),
                                                      isARepeat: false, keyCode: 123))
        content.fontSizeSlider.keyDown(with: leftArrow)
        XCTAssertEqual(textPreferences.pointSize, 24)

        XCTAssertTrue(content.fontSizeSlider.accessibilityPerformIncrement())
        XCTAssertEqual(textPreferences.pointSize, 25)
        XCTAssertTrue(content.fontSizeSlider.accessibilityPerformDecrement())
        XCTAssertEqual(textPreferences.pointSize, 24)
        textPreferences.setPointSize(18.5)
        XCTAssertTrue(content.fontSizeSlider.accessibilityPerformIncrement())
        XCTAssertEqual(textPreferences.pointSize, 19)
        textPreferences.setPointSize(18.5)
        XCTAssertTrue(content.fontSizeSlider.accessibilityPerformDecrement())
        XCTAssertEqual(textPreferences.pointSize, 18)
        content.fontSizeSlider.isEnabled = false
        XCTAssertFalse(content.fontSizeSlider.accessibilityPerformIncrement())
        XCTAssertEqual(textPreferences.pointSize, 18)
        content.fontSizeSlider.isEnabled = true

        for size in [12.0, 32.0] {
            content.fontSizeSlider.doubleValue = size
            XCTAssertTrue(content.fontSizeSlider.sendAction(content.fontSizeSlider.action, to: content.fontSizeSlider.target))
            XCTAssertEqual(Double(textPreferences.pointSize), size)
            XCTAssertEqual(Double(DocumentTextPreferences(defaults: defaults).pointSize), size)
        }

        textPreferences.decrease()
        XCTAssertEqual(content.fontSizeSlider.doubleValue, 30)
        XCTAssertEqual(content.fontSizeValue.stringValue, "30 пт")
        content.resetFontSizeButton.performClick(nil)
        XCTAssertEqual(textPreferences.pointSize, 16)
        XCTAssertEqual(content.fontSizeSlider.doubleValue, 16)
        XCTAssertEqual(content.fontSizeValue.stringValue, "16 пт")
        XCTAssertFalse(content.resetFontSizeButton.isEnabled)
        XCTAssertNil(defaults.object(forKey: "document.bodyFontSize"))
        XCTAssertEqual(defaults.double(forKey: "panel.expandedWidth"), 700)

        textPreferences.increase()
        XCTAssertTrue(content.resetFontSizeButton.isEnabled)
        XCTAssertEqual(content.fontSizeSlider.doubleValue, 18)
        textPreferences.reset()
        XCTAssertFalse(content.resetFontSizeButton.isEnabled)
        XCTAssertFalse(window.isVisible)
    }

    func testFontSizeSettingsHaveNativeAppearanceVisibleLabelsAndKeyboardOrder() throws {
        prepareApp()
        let suite = "NotchNotes.FontSizeSettingsLayoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let controller = SettingsWindowController(preferences: ToolbarPreferences(defaults: defaults),
                                                  textPreferences: DocumentTextPreferences(defaults: defaults))
        let window = try XCTUnwrap(controller.window)
        defer { window.close() }
        let content = try XCTUnwrap(window.contentView as? SettingsContentView)
        XCTAssertNil(window.appearance)
        XCTAssertEqual(content.fontSizeLabel.stringValue, "Размер текста")
        XCTAssertEqual(content.fontSizeSlider.accessibilityLabel(), content.fontSizeLabel.stringValue)
        XCTAssertFalse(content.resetFontSizeButton.isEnabled)
        XCTAssertTrue(content.hapticToggle.nextKeyView === content.fontSizeSlider)
        XCTAssertTrue(content.fontSizeSlider.nextKeyView === content.resetFontSizeButton)
        XCTAssertTrue(content.resetFontSizeButton.nextKeyView === content.previewToggle)
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: appearance)
            _ = try bitmap(content)
            for control in [content.fontSizeLabel, content.fontSizeSlider,
                            content.fontSizeValue, content.resetFontSizeButton] {
                XCTAssertTrue(content.bounds.contains(control.frame))
                XCTAssertGreaterThan(control.frame.width, 0)
                XCTAssertGreaterThan(control.frame.height, 0)
                XCTAssertFalse(control.hasAmbiguousLayout)
                XCTAssertNil(control.appearance)
            }
            XCTAssertLessThan(content.fontSizeSlider.frame.maxX, content.fontSizeValue.frame.minX)
            XCTAssertLessThan(content.fontSizeValue.frame.maxX, content.resetFontSizeButton.frame.minX)
        }
        XCTAssertFalse(window.isVisible)
    }

    func testTitleButtonTogglesCollectionWithoutOpeningNativeMenu() throws {
        prepareApp()
        let picker = NotePickerControl(frame: NSRect(x: 0, y: 0, width: 220, height: 36))
        var isShowingNotes = false
        let action = { isShowingNotes.toggle() }
        picker.update(title: "Рабочая заметка", isShowingNotes: false, action: action)
        XCTAssertEqual(picker.displayTitle, "Рабочая заметка")
        XCTAssertFalse(picker.isAccessibilityExpanded())
        XCTAssertNil(picker.menu)
        picker.performClick(nil)
        XCTAssertTrue(isShowingNotes)

        picker.update(title: "Рабочая заметка", isShowingNotes: true, action: action)
        XCTAssertTrue(picker.isShowingNotes)
        XCTAssertTrue(picker.isAccessibilityExpanded())
        XCTAssertEqual(picker.displayTitle, "Заметки")
        XCTAssertNil(picker.menu)
        picker.performClick(nil)
        XCTAssertFalse(isShowingNotes)
    }

    func testCustomControlFocusAppearanceInvalidatesWithItsWindowOnly() throws {
        prepareApp()
        let picker = NotePickerControl(frame: NSRect(x: 0, y: 0, width: 220, height: 36))
        let window = attach(picker, size: picker.frame.size)
        defer { window.close() }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            picker.needsDisplay = false
            NotificationCenter.default.post(name: name, object: window)
            XCTAssertTrue(picker.needsDisplay)
        }

        window.contentView = NSView(frame: picker.frame)
        XCTAssertNil(picker.window)
        picker.needsDisplay = false
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        XCTAssertFalse(picker.needsDisplay, "A detached control must stop observing its previous window")
        XCTAssertFalse(window.isVisible)
    }

    func testNativeHoverReversalPressDisableAndDetachmentCancelOldAnimation() throws {
        prepareApp()
        let controls: [PanelControlButton] = [
            NotePickerControl(frame: .zero), NoteTileButton(), NoteTilePinButton(),
            CollapsedTabControl(frame: .zero)
        ]
        for control in controls {
            let window = attach(control, size: NSSize(width: 220, height: 76))
            defer { window.close() }
            let originalFrame = control.frame
            control.setHovered(true)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.025))
            XCTAssertGreaterThan(control.hoverAmount, 0)
            let entered = control.hoverAmount
            control.setHovered(false)
            XCTAssertEqual(control.hoverAmount, NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : entered,
                           "Reversing a hover starts from its visible brightness")
            control.setHovered(true)
            control.highlight(true)
            XCTAssertEqual(control.hoverAmount, 1)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.13))
            XCTAssertTrue(control.cell?.isHighlighted == true)
            XCTAssertEqual(control.hoverAmount, 1, "An old hover must not alter a pressed control")
            control.highlight(false)
            control.setHovered(false)
            control.isEnabled = false
            XCTAssertEqual(control.hoverAmount, 0)
            XCTAssertFalse(control.isHovered)
            control.isEnabled = true
            control.setHovered(true)
            window.contentView = NSView(frame: originalFrame)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.13))
            XCTAssertEqual(control.hoverAmount, 0)
            XCTAssertFalse(control.isHovered)
            XCTAssertNil(control.window)
            XCTAssertEqual(control.frame, originalFrame)
            XCTAssertFalse(window.isVisible)
        }
    }

    func testNativeHoverHonorsReducedMotionAndHidingDuringAnAnimation() throws {
        prepareApp()
        let control = NotePickerControl(frame: .zero)
        let window = attach(control, size: NSSize(width: 220, height: 36))
        defer { window.close() }
        control.setHovered(true)
        control.usesReducedMotion = true
        XCTAssertEqual(control.hoverAmount, 1, "Changing the preference must immediately finish an active hover")
        control.setHovered(false)
        XCTAssertEqual(control.hoverAmount, 0)
        control.setHovered(true)
        XCTAssertEqual(control.hoverAmount, 1)
        control.usesReducedMotion = false
        control.setHovered(false)
        control.isHidden = true
        XCTAssertEqual(control.hoverAmount, 0)
        XCTAssertFalse(control.isHovered)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.13))
        XCTAssertEqual(control.hoverAmount, 0)
        control.isHidden = false
        XCTAssertEqual(control.hoverAmount, 0, "Unhiding must not restore stale pointer feedback")
        XCTAssertFalse(window.isVisible)
    }

    func testChevronHasStableTrailingSlotAndPressedBackgroundCoversRectangle() throws {
        prepareApp()
        let picker = NotePickerControl(frame: NSRect(x: 0, y: 0, width: 220, height: 36))
        picker.displayTitle = "Очень длинное название заметки для проверки отступов"
        let window = attach(picker, size: picker.frame.size)
        defer { window.close() }
        picker.layoutSubtreeIfNeeded()
        let chevron = try XCTUnwrap(picker.subviews.compactMap { $0 as? NSImageView }.first)
        let title = try XCTUnwrap(picker.subviews.compactMap { $0 as? NSTextField }.first)
        XCTAssertEqual(picker.bounds.maxX - chevron.frame.midX, 17, accuracy: 0.1)
        XCTAssertLessThanOrEqual(title.frame.maxX, chevron.frame.minX - 8 + 0.1)

        let normal = try bitmap(picker)
        picker.highlight(true)
        let pressed = try bitmap(picker)
        let normalLeft = try gray(normal, at: NSPoint(x: 4, y: 18), in: picker)
        let pressedLeft = try gray(pressed, at: NSPoint(x: 4, y: 18), in: picker)
        let pressedRight = try gray(pressed, at: NSPoint(x: 216, y: 18), in: picker)
        XCTAssertLessThan(normalLeft, 0.03)
        XCTAssertGreaterThan(pressedLeft, normalLeft + 0.10)
        XCTAssertEqual(pressedLeft, pressedRight, accuracy: 0.02)
        picker.highlight(false)
        picker.update(title: picker.displayTitle, isShowingNotes: true, action: {})
        let selected = try bitmap(picker)
        XCTAssertGreaterThan(try gray(selected, at: NSPoint(x: 4, y: 18), in: picker), normalLeft + 0.05)
        let selectedBorder = try gray(selected, at: NSPoint(x: 1, y: 18), in: picker)
        picker.usesIncreasedContrast = true
        let contrast = try bitmap(picker)
        XCTAssertGreaterThan(try gray(contrast, at: NSPoint(x: 0.5, y: 18), in: picker), selectedBorder + 0.25)
        XCTAssertFalse(window.isVisible)
        try writeIfRequested(normal, name: "note-picker-normal.png")
        try writeIfRequested(pressed, name: "note-picker-pressed.png")
        try writeIfRequested(selected, name: "note-picker-selected.png")
        try writeIfRequested(contrast, name: "note-picker-increased-contrast.png")
    }

    func testToolbarReservesSpaceOnlyForEnabledOptionalButtons() throws {
        prepareApp()
        let suite = "NotchNotes.ToolbarLayoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = ToolbarPreferences(defaults: defaults)
        let defaultWidth = try pickerWidth(in: toolbar(preferences))
        preferences.showsPreviewButton = true
        let previewWidth = try pickerWidth(in: toolbar(preferences))
        preferences.showsCollapseButton = true
        let allWidth = try pickerWidth(in: toolbar(preferences))
        XCTAssertEqual(defaultWidth - previewWidth, 36, accuracy: 0.1)
        XCTAssertEqual(previewWidth - allWidth, 36, accuracy: 0.1)
    }

    func testCaptureToolbarAndSettingsWithoutShowingWindows() throws {
        guard ProcessInfo.processInfo.environment["NOTCHNOTES_SNAPSHOT_DIR"] != nil else {
            throw XCTSkip("Set NOTCHNOTES_SNAPSHOT_DIR to capture offscreen previews.")
        }
        prepareApp()
        let suite = "NotchNotes.ToolbarSnapshotTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = ToolbarPreferences(defaults: defaults)
        for (name, enabled) in [("toolbar-default.png", false), ("toolbar-all-options.png", true)] {
            preferences.showsPreviewButton = enabled
            preferences.showsCollapseButton = enabled
            let view = toolbar(preferences)
            let window = attach(view, size: NSSize(width: 324, height: 36))
            defer { window.close() }
            try writeIfRequested(bitmap(view), name: name)
            XCTAssertFalse(window.isVisible)
        }
        let controller = SettingsWindowController(preferences: preferences,
                                                  textPreferences: DocumentTextPreferences(defaults: defaults))
        let window = try XCTUnwrap(controller.window)
        defer { window.close() }
        let content = try XCTUnwrap(window.contentView)
        window.appearance = NSAppearance(named: .aqua)
        try writeIfRequested(bitmap(content), name: "settings-light.png")
        window.appearance = NSAppearance(named: .darkAqua)
        try writeIfRequested(bitmap(content), name: "settings.png")
        XCTAssertFalse(window.isVisible)
    }

    private func prepareApp() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    private func toolbar(_ preferences: ToolbarPreferences) -> NSView {
        let store = NotesStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("notes.json"))
        let controller = PanelController(store: store, toolbarPreferences: preferences)
        let panel = NotesPanelView(store: store, controller: controller, toolbarPreferences: preferences)
        return NSHostingView(rootView: panel.toolbar.background(.black).preferredColorScheme(.dark))
    }

    private func pickerWidth(in view: NSView) throws -> CGFloat {
        let window = attach(view, size: NSSize(width: 324, height: 36))
        defer { window.close() }
        view.layoutSubtreeIfNeeded()
        let picker = try XCTUnwrap(descendants(of: view).compactMap { $0 as? NotePickerControl }.first)
        XCTAssertFalse(window.isVisible)
        return picker.frame.width
    }

    private func attach(_ view: NSView, size: NSSize) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        view.frame = NSRect(origin: .zero, size: size)
        window.contentView = view
        XCTAssertFalse(window.isVisible)
        return window
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }

    private func bitmap(_ view: NSView) throws -> NSBitmapImageRep {
        view.layoutSubtreeIfNeeded()
        let result = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: result)
        XCTAssertGreaterThan(result.pixelsWide, 0)
        return result
    }

    private func gray(_ bitmap: NSBitmapImageRep, at point: NSPoint, in view: NSView) throws -> CGFloat {
        let x = Int(point.x * CGFloat(bitmap.pixelsWide) / view.bounds.width)
        let y = Int(point.y * CGFloat(bitmap.pixelsHigh) / view.bounds.height)
        return try XCTUnwrap(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.genericRGB)).redComponent
    }

    private func writeIfRequested(_ bitmap: NSBitmapImageRep, name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["NOTCHNOTES_SNAPSHOT_DIR"] else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: directory.appendingPathComponent(name), options: .atomic)
    }
}
