import AppKit
import NotesCore
import XCTest
@testable import NotchNotes

@MainActor
final class PanelPullResolutionTests: XCTestCase {
    func testDeliberateFlicksCommitBeforeHalfwayAndReverseFlicksCanReturnAfterHalfway() throws {
        try check([
            .init(startedExpanded: false, progress: 0.15, velocity: 900, expected: true),
            .init(startedExpanded: true, progress: 0.85, velocity: -900, expected: false),
            .init(startedExpanded: false, progress: 0.65, velocity: -900, expected: false),
            .init(startedExpanded: true, progress: 0.35, velocity: 900, expected: true)
        ])
    }

    func testSlowReleasesUseTheMidpointAndTinyFastMovementsDoNotToggleThePanel() throws {
        try check([
            .init(startedExpanded: false, progress: 0.15, velocity: 100, expected: false),
            .init(startedExpanded: false, progress: 0.65, velocity: -100, expected: true),
            .init(startedExpanded: true, progress: 0.85, velocity: -100, expected: true),
            .init(startedExpanded: true, progress: 0.35, velocity: 100, expected: false),
            .init(startedExpanded: false, progress: 0.02, velocity: 2_000, expected: false),
            .init(startedExpanded: true, progress: 0.98, velocity: -2_000, expected: true)
        ])
    }

    func testCancelledPullsRestoreTheirInitialStateRegardlessOfVelocityOrProgress() throws {
        try check([
            .init(startedExpanded: false, progress: 0.85, velocity: 900, expected: false),
            .init(startedExpanded: true, progress: 0.15, velocity: -900, expected: true)
        ], cancelled: true)
    }

    private struct Release {
        let startedExpanded: Bool
        let progress: CGFloat
        // Positive values always mean the physical direction that expands the panel.
        let velocity: CGFloat
        let expected: Bool
    }

    private func check(_ releases: [Release], cancelled: Bool = false) throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        guard let screen = NSScreen.screens.first else {
            throw XCTSkip("A display is required for panel pull resolution")
        }
        for edge in ScreenEdge.allCases {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NotchNotes.PullResolution.\(UUID())")
            let suite = "NotchNotes.PullResolution.\(UUID())"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defaults.set(edge.rawValue, forKey: "panel.screenEdge")
            let store = NotesStore(fileURL: directory.appendingPathComponent("notes.json"))
            let preferences = ToolbarPreferences(defaults: defaults)
            let controller = PanelController(store: store, toolbarPreferences: preferences, defaults: defaults,
                                             haptics: PanelHaptics(preferences: preferences, performAlignment: {}),
                                             shouldReduceMotion: { true })
            controller.preparePanel(on: screen)
            defer {
                controller.shutdown()
                defaults.removePersistentDomain(forName: suite)
                try? FileManager.default.removeItem(at: directory)
            }
            let sign: CGFloat = edge == .right ? -1 : 1
            for release in releases {
                if release.startedExpanded { controller.expand() }
                else { controller.collapse() }
                let expandedWidth = controller.contentSize.width
                let collapsedWidth = PanelGeometry.collapsedFrame(screenFrame: screen.frame, visibleFrame: screen.visibleFrame, edge: edge).width
                XCTAssertTrue(controller.beginPanelPull())
                let translation = (release.progress - (release.startedExpanded ? 1 : 0)) * (expandedWidth - collapsedWidth) * sign
                controller.updatePanelPull(translation)
                controller.endPanelPull(cancelled, velocity: release.velocity * sign)
                XCTAssertEqual(controller.isExpanded, release.expected,
                               "\(edge), start=\(release.startedExpanded), progress=\(release.progress), velocity=\(release.velocity)")
                XCTAssertFalse(controller.isPullingPanel)
                XCTAssertFalse(controller.isTransitioning)
                XCTAssertFalse(try XCTUnwrap(controller.window).isVisible)
            }
        }
    }
}
