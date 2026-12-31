import AppKit
import SwiftUI
import XCTest
@testable import NotchNotes

@MainActor
final class DocumentTextTests: XCTestCase {
    func testTextSizePersistsClampsAndResetsIndependently() throws {
        let suite = "NotchNotes.DocumentTextTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(700, forKey: "panel.expandedWidth")
        let preferences = DocumentTextPreferences(defaults: defaults)
        XCTAssertEqual(preferences.pointSize, 16)
        for _ in 0..<12 { preferences.increase() }
        XCTAssertEqual(preferences.pointSize, 32)
        XCTAssertFalse(preferences.canIncrease)
        XCTAssertEqual(DocumentTextPreferences(defaults: defaults).pointSize, 32)
        for _ in 0..<12 { preferences.decrease() }
        XCTAssertEqual(preferences.pointSize, 12)
        XCTAssertFalse(preferences.canDecrease)
        preferences.reset()
        XCTAssertEqual(DocumentTextPreferences(defaults: defaults).pointSize, 16)
        XCTAssertNil(defaults.object(forKey: "document.bodyFontSize"))
        XCTAssertEqual(defaults.double(forKey: "panel.expandedWidth"), 700)
        defaults.set(-1, forKey: "document.bodyFontSize")
        XCTAssertEqual(DocumentTextPreferences(defaults: defaults).pointSize, 16)
    }

    func testPreviewZoomKeepsSelectionAndInteractiveTaskOnSameNativeViews() throws {
        _ = NSApplication.shared
        let model = PreviewZoomModel()
        let host = NSHostingView(rootView: PreviewZoomHarness(model: model))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        pump(host)
        let preview = try XCTUnwrap(descendants(of: host).compactMap { $0 as? NSTextView }.first)
        let checkbox = try XCTUnwrap(descendants(of: preview).compactMap { $0 as? NSButton }.first)
        let selection = (preview.string as NSString).range(of: "Tea")
        preview.setSelectedRange(selection)
        model.bodyFontSize = 32
        pump(host)
        XCTAssertTrue(descendants(of: host).contains { $0 === preview })
        XCTAssertTrue(descendants(of: preview).contains { $0 === checkbox })
        XCTAssertEqual(preview.selectedRange(), selection)
        let font = try XCTUnwrap(preview.textStorage?.attribute(.font, at: selection.location, effectiveRange: nil) as? NSFont)
        XCTAssertEqual(font.pointSize, 32)
        XCTAssertGreaterThanOrEqual(checkbox.frame.width, 40)
        XCTAssertGreaterThanOrEqual(checkbox.frame.height, 40)
        XCTAssertEqual(model.source, "# Heading\n\n- [ ] Tea")
        checkbox.performClick(nil)
        pump(host)
        XCTAssertEqual(model.source, "# Heading\n\n- [x] Tea")
        XCTAssertEqual(checkbox.state, .on)
        XCTAssertFalse(window.isVisible)
    }

    private func pump(_ view: NSView) {
        let until = Date(timeIntervalSinceNow: 0.06)
        repeat {
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
        } while Date() < until
        view.layoutSubtreeIfNeeded()
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}

@MainActor
private final class PreviewZoomModel: ObservableObject {
    @Published var source = "# Heading\n\n- [ ] Tea"
    @Published var bodyFontSize: CGFloat = 16
    let noteID = UUID()
    let focusRequest = UUID()
}

private struct PreviewZoomHarness: View {
    @ObservedObject var model: PreviewZoomModel

    var body: some View {
        MarkdownPreview(source: $model.source, noteID: model.noteID,
                        focusRequest: model.focusRequest, bodyFontSize: model.bodyFontSize)
            .preferredColorScheme(.dark)
    }
}
