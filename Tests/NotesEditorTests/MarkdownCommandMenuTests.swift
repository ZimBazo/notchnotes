import AppKit
import NotesCore
import XCTest
@testable import NotesEditor

@MainActor
final class MarkdownCommandMenuTests: XCTestCase {
    func testKeyboardFiltersNavigatesInsertsAndUndoRestoresSource() throws {
        let (editor, window) = makeEditor("До\n/h")
        defer { window.close() }
        XCTAssertTrue(editor.isShowingCommandMenu)
        XCTAssertEqual(editor.commandMenu.visibleCommands, [.heading1, .heading2, .heading3, .task])
        editor.keyDown(with: try key(125))
        XCTAssertEqual(editor.commandMenu.selectedCommand, .heading2)
        var changed: String?
        editor.onTextChange = { changed = $0 }
        editor.keyDown(with: try key(36))
        XCTAssertEqual(editor.string, "До\n## ")
        XCTAssertEqual(changed, editor.string)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 6, length: 0))
        XCTAssertFalse(editor.isShowingCommandMenu)
        editor.undoManager?.undo()
        XCTAssertEqual(editor.string, "До\n/h")
        editor.undoManager?.redo()
        XCTAssertEqual(editor.string, "До\n## ")
        XCTAssertFalse(window.isVisible)
    }

    func testEscapeDismissesUntilInputChangesAndDoesNotAlterSource() throws {
        let (editor, window) = makeEditor("/")
        defer { window.close() }
        editor.keyDown(with: try key(53))
        XCTAssertFalse(editor.isShowingCommandMenu)
        editor.commandMenu.update()
        XCTAssertFalse(editor.isShowingCommandMenu)
        XCTAssertEqual(editor.string, "/")
        editor.insertText("task", replacementRange: editor.selectedRange())
        XCTAssertTrue(editor.isShowingCommandMenu)
        XCTAssertEqual(editor.commandMenu.visibleCommands, [.task])
    }

    func testMouseChoiceUsesNativeButtonAndPreservesSuffix() throws {
        let (editor, window) = makeEditor("/taskТекст")
        defer { window.close() }
        editor.setSelectedRange(NSRange(location: 5, length: 0))
        let button = try XCTUnwrap(descendants(editor).compactMap { $0 as? NSButton }.first { $0.title == "Задача" })
        button.performClick(nil)
        XCTAssertEqual(editor.string, "- [ ] Текст")
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 6, length: 0))
        XCTAssertFalse(editor.isShowingCommandMenu)
        XCTAssertFalse(window.isVisible)
    }

    func testEmptyFilterReadOnlyAndIME() {
        let (editor, window) = makeEditor("/ничего")
        defer { window.close() }
        XCTAssertTrue(editor.isShowingCommandMenu)
        XCTAssertTrue(editor.commandMenu.visibleCommands.isEmpty)
        editor.isEditable = false
        XCTAssertFalse(editor.isShowingCommandMenu)
        editor.isEditable = true
        XCTAssertTrue(editor.isShowingCommandMenu)
        editor.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: editor.selectedRange())
        XCTAssertFalse(editor.isShowingCommandMenu)
        editor.unmarkText()
        XCTAssertTrue(editor.isShowingCommandMenu)
    }

    func testMenuStaysInsideVisibleEditorAtBottomAndInsertsCode() throws {
        let (editor, window) = makeEditor("One\nTwo\nThree\nFour\nFive\nSix\nSeven\n/code")
        defer { window.close() }
        editor.layoutSubtreeIfNeeded()
        let menu = try XCTUnwrap(editor.subviews.first { $0.accessibilityLabel() == "Вставить Markdown" })
        XCTAssertTrue(editor.visibleRect.contains(menu.frame), "viewport \(editor.visibleRect), menu \(menu.frame)")
        editor.keyDown(with: try key(48))
        XCTAssertTrue(editor.string.hasSuffix("```\n\n```"))
        XCTAssertEqual((editor.string as NSString).substring(from: editor.selectedRange().location), "\n```")
    }

    func testScrollUpdatesMenuAndHidesItWhenCaretLeavesViewport() throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 324, height: 400),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let scroll = NSScrollView(frame: window.contentView!.bounds)
        window.contentView = scroll
        let editor = MarkdownTextView()
        editor.frame = NSRect(x: 0, y: 0, width: 324, height: 1600)
        scroll.documentView = editor
        let source = String(repeating: "Line\n", count: 20) + "/"
        editor.loadSource(source)
        editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 350))
        editor.commandMenu.update()
        XCTAssertTrue(editor.isShowingCommandMenu)
        let menu = try XCTUnwrap(editor.subviews.first { $0.accessibilityLabel() == "Вставить Markdown" })
        XCTAssertTrue(editor.visibleRect.contains(menu.frame), "viewport \(editor.visibleRect), menu \(menu.frame)")
        scroll.contentView.scroll(to: .zero)
        XCTAssertFalse(editor.isShowingCommandMenu)
        XCTAssertEqual(editor.string, source)
        XCTAssertFalse(window.isVisible)
    }

    private func makeEditor(_ source: String) -> (MarkdownTextView, NSWindow) {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 324, height: 400),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scroll = NSScrollView(frame: window.contentView!.bounds)
        window.contentView = scroll
        let editor = MarkdownTextView()
        editor.frame = scroll.bounds
        editor.minSize = scroll.bounds.size
        scroll.documentView = editor
        editor.loadSource(source)
        editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        return (editor, window)
    }

    private func key(_ code: UInt16) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                      windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                                      isARepeat: false, keyCode: code))
    }

    private func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
}
