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
        let controller = SettingsWindowController(preferences: preferences)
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
        let controller = SettingsWindowController(preferences: preferences)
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
