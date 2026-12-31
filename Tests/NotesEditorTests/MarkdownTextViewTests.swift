import AppKit
import NotesCore
import XCTest
@testable import NotesEditor

@MainActor
final class MarkdownTextViewTests: XCTestCase {
    func testDocumentZoomPreservesSourceSelectionAndTypingUndoAndScalesTasks() throws {
        let source = "# Heading\n\n- [ ] Tea\n\nBody `code`"
        let editor = makeEditor(source)
        let window = attachToWindow(editor)
        defer { window.close() }
        editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        editor.insertText("!", replacementRange: editor.selectedRange())
        editor.breakUndoCoalescing()
        let selection = NSRange(location: (source as NSString).range(of: "Body").location, length: 4)
        editor.setSelectedRange(selection)
        var sourceUpdates = 0
        editor.onTextChange = { _ in sourceUpdates += 1 }
        editor.bodyFontSize = 32
        editor.layoutSubtreeIfNeeded()
        XCTAssertEqual(editor.string, source + "!")
        XCTAssertEqual(editor.selectedRange(), selection)
        XCTAssertEqual(sourceUpdates, 0)
        let storage = try XCTUnwrap(editor.textStorage)
        let heading = try XCTUnwrap(storage.attribute(.font, at: 2, effectiveRange: nil) as? NSFont)
        let body = try XCTUnwrap(storage.attribute(.font, at: selection.location, effectiveRange: nil) as? NSFont)
        let codeRange = (source as NSString).range(of: "code")
        let code = try XCTUnwrap(storage.attribute(.font, at: codeRange.location, effectiveRange: nil) as? NSFont)
        XCTAssertEqual(heading.pointSize, 52)
        XCTAssertEqual(body.pointSize, 32)
        XCTAssertEqual(code.pointSize, 28)
        let task = try XCTUnwrap(MarkdownDocument(source).tasks.first)
        let button = try XCTUnwrap(editor.subviews.compactMap { $0 as? NSButton }.first)
        XCTAssertEqual(button.frame.size, NSSize(width: 44, height: 44))
        let manager = try XCTUnwrap(editor.layoutManager)
        let glyph = manager.glyphIndexForCharacter(at: task.contentRange.location)
        let row = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        XCTAssertEqual(button.frame.midY, editor.textContainerOrigin.y + row.midY, accuracy: 0.5)
        editor.undoManager?.undo()
        XCTAssertEqual(editor.string, source)
        XCTAssertEqual(editor.bodyFontSize, 32)
    }

    func testChangingTextSizeDuringCompositionWaitsForCommit() throws {
        let editor = makeEditor("Body ")
        let window = attachToWindow(editor)
        defer { window.close() }
        editor.setSelectedRange(NSRange(location: 5, length: 0))
        editor.setMarkedText("日本語", selectedRange: NSRange(location: 3, length: 0), replacementRange: editor.selectedRange())
        let markedRange = editor.markedRange()
        editor.bodyFontSize = 32
        XCTAssertTrue(editor.hasMarkedText())
        XCTAssertEqual(editor.markedRange(), markedRange)
        XCTAssertEqual(editor.string, "Body 日本語")
        editor.unmarkText()
        let font = try XCTUnwrap(editor.textStorage?.attribute(.font, at: 5, effectiveRange: nil) as? NSFont)
        XCTAssertEqual(font.pointSize, 32)
        XCTAssertEqual(editor.string, "Body 日本語")
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 8, length: 0))
    }

    func testLiveFormattingKeepsExactSourceAndRevealsSyntaxOnActiveLine() throws {
        let source = "# Заголовок 📝\n**Жирный** и *курсив*\nПоследняя строка"
        let editor = makeEditor(source)
        editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        let storage = try XCTUnwrap(editor.textStorage)
        let headingFont = try XCTUnwrap(storage.attribute(.font, at: 2, effectiveRange: nil) as? NSFont)
        XCTAssertGreaterThan(headingFont.pointSize, 16)
        let strongRange = (source as NSString).range(of: "Жирный")
        let strongFont = try XCTUnwrap(storage.attribute(.font, at: strongRange.location, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(NSFontManager.shared.traits(of: strongFont).contains(.boldFontMask))
        XCTAssertEqual(editor.string, source)
        XCTAssertTrue(isHidden(0, in: editor))
        XCTAssertTrue(isHidden(strongRange.location - 1, in: editor))
        editor.setSelectedRange(NSRange(location: 3, length: 0))
        XCTAssertFalse(isHidden(0, in: editor))
        XCTAssertTrue(isHidden(strongRange.location - 1, in: editor))
        editor.showsSource = true
        XCTAssertFalse(isHidden(strongRange.location - 1, in: editor))
        XCTAssertEqual(editor.string, source)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 3, length: 0))
    }

    func testTaskCheckboxTogglePreservesUnicodeSelectionAndSupportsUndoRedo() throws {
        let source = "📝 Мысли\n- [ ] Купить чай ☕️\n- [x] Сделано"
        let editor = makeEditor(source)
        let window = attachToWindow(editor)
        defer { window.close() }
        let task = try XCTUnwrap(MarkdownDocument(source).tasks.first)
        let selection = NSRange(location: 3, length: 2)
        editor.setSelectedRange(selection)
        var changed: String?
        editor.onTextChange = { changed = $0 }
        let checkbox = try XCTUnwrap(editor.subviews.compactMap { $0 as? NSButton }.first { $0.tag == task.stateRange.location })
        checkbox.performClick(nil)
        let expected = source.replacingOccurrences(of: "[ ]", with: "[x]")
        XCTAssertEqual(editor.string, expected)
        XCTAssertEqual(changed, expected)
        XCTAssertEqual(editor.selectedRange(), selection)
        XCTAssertTrue(editor.subviews.contains { $0 === checkbox })
        XCTAssertEqual(editor.subviews.compactMap { $0 as? NSButton }.filter { $0.state == .on }.count, 2)
        XCTAssertTrue(try XCTUnwrap(editor.undoManager).canUndo)
        editor.undoManager?.undo()
        XCTAssertEqual(editor.string, source)
        editor.undoManager?.redo()
        XCTAssertEqual(editor.string, expected)
    }

    func testEmptyTaskRevealsSourceAndContinuesThenExitsOnReturn() throws {
        let editor = makeEditor("- [x] Tea")
        let window = attachToWindow(editor)
        defer { window.close() }
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        editor.insertNewline(nil)
        XCTAssertEqual(editor.string, "- [x] Tea\n- [ ] ")
        editor.layoutSubtreeIfNeeded()
        let tasks = MarkdownDocument(editor.string).tasks
        let emptyTask = try XCTUnwrap(tasks.last)
        XCTAssertEqual(editor.subviews.compactMap { $0 as? NSButton }.map(\.tag), [tasks[0].stateRange.location])
        XCTAssertFalse(isHidden(emptyTask.prefixRange.location, in: editor))
        editor.setSelectedRange(NSRange(location: tasks[0].contentRange.location, length: 0))
        editor.layoutSubtreeIfNeeded()
        let emptyCheckbox = try XCTUnwrap(editor.subviews.compactMap { $0 as? NSButton }.first)
        XCTAssertEqual(emptyCheckbox.tag, emptyTask.stateRange.location)
        XCTAssertGreaterThanOrEqual(emptyCheckbox.frame.height, 18)
        XCTAssertTrue(emptyCheckbox.frame.minY.isFinite)
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        editor.insertNewline(nil)
        XCTAssertEqual(editor.string, "- [x] Tea\n")
    }

    func testReturnPreservesTaskListMarkerAndQuoteIndentation() {
        for (source, expected) in [
            ("+ [x] Tea", "+ [x] Tea\n+ [ ] "),
            ("  > 7. [ ] Tea", "  > 7. [ ] Tea\n  > 8. [ ] ")
        ] {
            let editor = makeEditor(source)
            editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
            editor.insertNewline(nil)
            XCTAssertEqual(editor.string, expected)
        }
    }

    func testCheckboxesAlignWithTaskRowsAfterBlankLinesAndForEmptyTasks() throws {
        let source = "# Heading\n\n**Bold**\n\n- [ ] Tea\n- [x] Done\n- [ ] \n\nEnd"
        let editor = makeEditor(source)
        editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        let manager = try XCTUnwrap(editor.layoutManager)
        let container = try XCTUnwrap(editor.textContainer)
        manager.ensureLayout(for: container)
        editor.layoutSubtreeIfNeeded()
        for task in MarkdownDocument(source).tasks {
            let button = try XCTUnwrap(editor.subviews.compactMap { $0 as? NSButton }.first { $0.tag == task.stateRange.location })
            let anchor = task.contentRange.length > 0 ? task.contentRange.location : task.contentRange.location - 1
            let glyph = manager.glyphIndexForCharacter(at: anchor)
            let row = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            XCTAssertEqual(button.frame.midY, editor.textContainerOrigin.y + row.midY, accuracy: 0.5)
            if task.contentRange.length > 0 {
                XCTAssertEqual(button.frame.maxX + 2, editor.textContainerOrigin.x + manager.location(forGlyphAt: glyph).x, accuracy: 0.5)
            }
        }
        let buttons = editor.subviews.compactMap { $0 as? NSButton }.sorted { $0.tag < $1.tag }
        XCTAssertGreaterThan(buttons[1].frame.minY, buttons[0].frame.maxY)
        XCTAssertGreaterThan(buttons[2].frame.minY, buttons[1].frame.maxY)
    }

    func testBackspaceAtTaskTextStartRemovesWholePrefixAndUndoRestoresIt() throws {
        let source = "- [ ] Записать"
        let editor = makeEditor(source)
        let window = attachToWindow(editor)
        defer { window.close() }
        editor.setSelectedRange(NSRange(location: 6, length: 0))
        editor.deleteBackward(nil)
        XCTAssertEqual(editor.string, "Записать")
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: 0))
        editor.undoManager?.undo()
        XCTAssertEqual(editor.string, source)
    }

    func testSourceModeShowsLiteralTaskAndDoesNotLoseTypingUndo() {
        let source = "- [ ] Task\n**bold**"
        let editor = makeEditor(source)
        let window = attachToWindow(editor)
        defer { window.close() }
        editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        editor.insertText("!", replacementRange: editor.selectedRange())
        editor.showsSource = true
        XCTAssertTrue(editor.subviews.compactMap { $0 as? NSButton }.isEmpty)
        editor.showsSource = false
        XCTAssertEqual(editor.string, source + "!")
        editor.undoManager?.undo()
        XCTAssertEqual(editor.string, source)
    }

    func testCommandToggleAtNextTaskStartChangesThatTask() throws {
        let source = "- [ ] First\n- [ ] Second"
        let editor = makeEditor(source)
        let secondTask = try XCTUnwrap(MarkdownDocument(source).tasks.last)
        editor.setSelectedRange(NSRange(location: secondTask.lineRange.location, length: 0))
        editor.toggleCurrentTask(nil)
        XCTAssertEqual(editor.string, "- [ ] First\n- [x] Second")
    }

    func testReadOnlyTransitionDisablesExistingCheckbox() throws {
        let source = "- [ ] Task\nEnd"
        let editor = makeEditor(source)
        editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        let button = try XCTUnwrap(editor.subviews.compactMap { $0 as? NSButton }.first)
        editor.isEditable = false
        XCTAssertFalse(button.isEnabled)
        button.performClick(nil)
        XCTAssertEqual(editor.string, source)
        XCTAssertEqual(button.state, .off)
        editor.isEditable = true
        XCTAssertTrue(button.isEnabled)
        button.performClick(nil)
        XCTAssertEqual(editor.string, "- [x] Task\nEnd")
    }

    func testMarkedTextCanCommitUnicodeWithoutSourceRewrites() {
        let editor = makeEditor("# Heading\n")
        let window = attachToWindow(editor)
        defer { window.close() }
        editor.setSelectedRange(NSRange(location: 10, length: 0))
        editor.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: editor.selectedRange())
        XCTAssertTrue(editor.hasMarkedText())
        editor.setMarkedText("日本語", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        editor.unmarkText()
        XCTAssertFalse(editor.hasMarkedText())
        XCTAssertEqual(editor.string, "# Heading\n日本語")
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 13, length: 0))
    }

    func testTaskPrefixIsEditableWithArrowsAndLineStart() throws {
        let source = "Before\n- [ ] Task"
        let editor = makeEditor(source)
        let task = try XCTUnwrap(MarkdownDocument(source).tasks.first)
        editor.setSelectedRange(NSRange(location: task.contentRange.location, length: 0))
        XCTAssertTrue(editor.subviews.compactMap { $0 as? NSButton }.isEmpty)
        XCTAssertFalse(isHidden(task.prefixRange.location, in: editor))
        editor.moveLeft(nil)
        XCTAssertEqual(editor.selectedRange().location, task.contentRange.location - 1)
        editor.moveRight(nil)
        XCTAssertEqual(editor.selectedRange().location, task.contentRange.location)
        editor.setSelectedRange(NSRange(location: task.contentRange.location + 2, length: 0))
        editor.moveToBeginningOfLine(nil)
        XCTAssertEqual(editor.selectedRange().location, task.lineRange.location)
        editor.insertText("New ", replacementRange: editor.selectedRange())
        XCTAssertEqual(editor.string, "Before\nNew - [ ] Task")
    }

    func testTaskSelectionRevealsOnlySelectedLinesWithoutChangingSourceOrUndo() throws {
        let source = "Before\n- [ ] First\n> - [x] Second\nEnd"
        let editor = makeEditor(source)
        let tasks = MarkdownDocument(source).tasks
        let first = tasks[0]
        let second = tasks[1]
        let secondQuote = second.lineRange.location
        let window = attachToWindow(editor)
        defer { window.close() }
        XCTAssertEqual(editor.subviews.compactMap { $0 as? NSButton }.count, 2)
        for task in tasks { XCTAssertTrue(isHidden(task.prefixRange.location, in: editor)) }
        editor.setSelectedRange(NSRange(location: first.stateRange.location, length: 0))
        XCTAssertEqual(editor.selectedRange().location, first.stateRange.location)
        XCTAssertFalse(isHidden(first.prefixRange.location, in: editor))
        XCTAssertTrue(isHidden(second.prefixRange.location, in: editor))
        XCTAssertEqual(editor.subviews.compactMap { $0 as? NSButton }.map(\.tag), [second.stateRange.location])
        let activeStyle = try XCTUnwrap(editor.textStorage?.attribute(.paragraphStyle, at: first.prefixRange.location,
                                                                    effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertEqual(activeStyle.firstLineHeadIndent, 0)
        editor.setSelectedRange(NSRange(location: first.contentRange.location,
                                        length: second.contentRange.location - first.contentRange.location + 1))
        XCTAssertTrue(editor.subviews.compactMap { $0 as? NSButton }.isEmpty)
        XCTAssertFalse(isHidden(first.prefixRange.location, in: editor))
        XCTAssertFalse(isHidden(secondQuote, in: editor))
        XCTAssertFalse(isHidden(second.prefixRange.location, in: editor))
        editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        XCTAssertEqual(editor.subviews.compactMap { $0 as? NSButton }.count, 2)
        XCTAssertTrue(isHidden(secondQuote, in: editor))
        XCTAssertEqual(editor.string, source)
        XCTAssertFalse(try XCTUnwrap(editor.undoManager).canUndo)
    }

    func testQuotedListCollapsesOnlyQuotePrefixAwayFromSelection() throws {
        let source = "> - Unordered\n> > 12. Ordered\nEnd"
        let editor = makeEditor(source)
        editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        for line in MarkdownDocument(source).lines where line.listKind != nil {
            for syntax in line.syntaxRanges.prefix(line.quoteDepth) {
                XCTAssertTrue(isHidden(syntax.location, in: editor))
            }
            let marker = try XCTUnwrap(line.syntaxRanges.last)
            XCTAssertFalse(isHidden(marker.location, in: editor))
            editor.setSelectedRange(NSRange(location: line.textRange.location, length: 0))
            for syntax in line.syntaxRanges { XCTAssertFalse(isHidden(syntax.location, in: editor)) }
            editor.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        }
        XCTAssertEqual(editor.string, source)
    }

    func testMarkedTaskTextCommitsUnicodeWhilePrefixStaysEditable() throws {
        let source = "Before\n- [ ] "
        let editor = makeEditor(source)
        let task = try XCTUnwrap(MarkdownDocument(source).tasks.first)
        let window = attachToWindow(editor)
        defer { window.close() }
        editor.setSelectedRange(NSRange(location: task.contentRange.location, length: 0))
        editor.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: editor.selectedRange())
        XCTAssertTrue(editor.hasMarkedText())
        editor.setMarkedText("日本語", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        editor.unmarkText()
        XCTAssertEqual(editor.string, source + "日本語")
        XCTAssertEqual(editor.selectedRange(), NSRange(location: task.contentRange.location + 3, length: 0))
        XCTAssertTrue(editor.subviews.compactMap { $0 as? NSButton }.isEmpty)
        XCTAssertFalse(isHidden(task.prefixRange.location, in: editor))
    }

    private func makeEditor(_ source: String) -> MarkdownTextView {
        _ = NSApplication.shared
        let editor = MarkdownTextView()
        editor.frame = NSRect(x: 0, y: 0, width: 320, height: 400)
        editor.loadSource(source)
        return editor
    }

    private func attachToWindow(_ editor: MarkdownTextView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = editor
        return window
    }

    private func isHidden(_ character: Int, in editor: MarkdownTextView) -> Bool {
        guard let manager = editor.layoutManager, let container = editor.textContainer else { return false }
        manager.ensureGlyphs(forCharacterRange: NSRange(location: 0, length: (editor.string as NSString).length))
        manager.ensureLayout(for: container)
        return manager.propertyForGlyph(at: manager.glyphIndexForCharacter(at: character)).contains(.null)
    }
}
