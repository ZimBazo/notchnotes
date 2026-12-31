import AppKit
import XCTest
@testable import NotesEditor

@MainActor
final class EditorSnapshotTests: XCTestCase {
    func testCaptureEditorWithoutShowingWindow() throws {
        guard let outputPath = ProcessInfo.processInfo.environment["NOTCHNOTES_SNAPSHOT_DIR"] else {
            throw XCTSkip("Set NOTCHNOTES_SNAPSHOT_DIR to capture offscreen previews.")
        }
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let directory = URL(fileURLWithPath: outputPath, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let size = NSSize(width: 324, height: 480)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        defer { window.close() }
        let surface = SnapshotSurface(frame: NSRect(origin: .zero, size: size))
        window.contentView = surface
        let editor = MarkdownTextView()
        editor.frame = surface.bounds.insetBy(dx: 16, dy: 16)
        surface.addSubview(editor)
        let source = "# Заметки\n\n**Жирный** и *курсив*\n\n- [ ] Купить чай\n- [x] Проверено\n- [ ] \n\n> Короткая цитата\n\n`let note = \"Hello\"`\n\nКонец"
        editor.loadSource(source)
        editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        try capture(surface, in: window, to: directory.appendingPathComponent("live-markdown.png"))
        editor.setSelectedRange(NSRange(location: (source as NSString).range(of: "Жирный").location, length: 0))
        try capture(surface, in: window, to: directory.appendingPathComponent("active-line.png"))
        editor.setSelectedRange(NSRange(location: (source as NSString).range(of: "Купить").location, length: 0))
        try capture(surface, in: window, to: directory.appendingPathComponent("active-task.png"))
        editor.showsSource = true
        try capture(surface, in: window, to: directory.appendingPathComponent("markdown-source.png"))
        XCTAssertEqual(editor.string, source)
        editor.showsSource = false
        let commands = "# Вставить элемент\n\n/"
        editor.loadSource(commands)
        editor.setSelectedRange(NSRange(location: (commands as NSString).length, length: 0))
        XCTAssertTrue(editor.isShowingCommandMenu)
        try capture(surface, in: window, to: directory.appendingPathComponent("slash-menu.png"))
        editor.insertText("зада", replacementRange: editor.selectedRange())
        try capture(surface, in: window, to: directory.appendingPathComponent("slash-filter.png"))
    }

    private func capture(_ view: NSView, in window: NSWindow, to url: URL) throws {
        XCTAssertFalse(window.isVisible)
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: url, options: .atomic)
        XCTAssertGreaterThan(bitmap.pixelsWide, 0)
        XCTAssertGreaterThan(data.count, 1_000)
        XCTAssertFalse(window.isVisible)
    }
}

private final class SnapshotSurface: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        dirtyRect.fill()
    }
}
