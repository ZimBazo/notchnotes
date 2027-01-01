import AppKit
import XCTest
@testable import NotchNotes

@MainActor
final class PanelHapticsTests: XCTestCase {
    func testHapticPreferenceStartsEnabledAndPersistsIndependently() throws {
        let suite = "NotchNotes.HapticPreferencesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = ToolbarPreferences(defaults: defaults)
        XCTAssertTrue(preferences.usesHapticFeedback)
        preferences.usesHapticFeedback = false
        preferences.showsPreviewButton = true
        let restored = ToolbarPreferences(defaults: defaults)
        XCTAssertFalse(restored.usesHapticFeedback)
        XCTAssertTrue(restored.showsPreviewButton)
        XCTAssertFalse(restored.showsCollapseButton)
        restored.usesHapticFeedback = true
        XCTAssertTrue(ToolbarPreferences(defaults: defaults).usesHapticFeedback)
    }

    func testResizeFeedbackOccursOncePerBoundaryAndRearmsAfterLeaving() throws {
        let suite = "NotchNotes.HapticBoundaryTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = ToolbarPreferences(defaults: defaults)
        var feedbackCount = 0
        let haptics = PanelHaptics(preferences: preferences, performAlignment: { feedbackCount += 1 })
        haptics.updateResizeBoundaries([])
        haptics.updateResizeBoundaries([.minimumWidth])
        haptics.updateResizeBoundaries([.minimumWidth])
        XCTAssertEqual(feedbackCount, 1)
        haptics.updateResizeBoundaries([.minimumWidth, .minimumHeight])
        XCTAssertEqual(feedbackCount, 2)
        haptics.updateResizeBoundaries([])
        haptics.updateResizeBoundaries([.minimumWidth, .minimumHeight])
        XCTAssertEqual(feedbackCount, 3)
        haptics.resetResize()
        haptics.updateResizeBoundaries([.minimumWidth])
        XCTAssertEqual(feedbackCount, 4)
        haptics.resetResize(boundaries: [.standardWidth, .standardHeight])
        haptics.updateResizeBoundaries([.standardWidth, .standardHeight])
        XCTAssertEqual(feedbackCount, 4)
    }

    func testDisablingFeedbackAppliesImmediatelyWithoutReplayingAnExistingBoundary() throws {
        let suite = "NotchNotes.HapticDisabledTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = ToolbarPreferences(defaults: defaults)
        var feedbackCount = 0
        let haptics = PanelHaptics(preferences: preferences, performAlignment: { feedbackCount += 1 })
        preferences.usesHapticFeedback = false
        haptics.alignment()
        haptics.updateResizeBoundaries([.maximumWidth])
        preferences.usesHapticFeedback = true
        haptics.updateResizeBoundaries([.maximumWidth])
        XCTAssertEqual(feedbackCount, 0)
        haptics.updateResizeBoundaries([])
        haptics.updateResizeBoundaries([.maximumWidth])
        haptics.alignment()
        XCTAssertEqual(feedbackCount, 2)
    }

    func testSettingsHapticCheckboxUpdatesPreferenceAndFollowsExternalChanges() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let suite = "NotchNotes.HapticSettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = ToolbarPreferences(defaults: defaults)
        let controller = SettingsWindowController(preferences: preferences,
                                                  textPreferences: DocumentTextPreferences(defaults: defaults))
        let window = try XCTUnwrap(controller.window)
        defer { window.close() }
        let content = try XCTUnwrap(window.contentView as? SettingsContentView)
        content.layoutSubtreeIfNeeded()
        XCTAssertEqual(content.hapticToggle.state, .on)
        XCTAssertTrue(content.bounds.contains(content.hapticToggle.frame))
        XCTAssertTrue(content.collapseToggle.nextKeyView === content.hapticToggle)
        XCTAssertTrue(content.hapticToggle.nextKeyView === content.fontSizeSlider)
        content.hapticToggle.performClick(nil)
        XCTAssertFalse(preferences.usesHapticFeedback)
        XCTAssertFalse(ToolbarPreferences(defaults: defaults).usesHapticFeedback)
        preferences.usesHapticFeedback = true
        XCTAssertEqual(content.hapticToggle.state, .on)
        XCTAssertFalse(window.isVisible)
    }
}
