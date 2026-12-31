import XCTest
@testable import NotesCore

final class MarkdownCommandTests: XCTestCase {
    func testContextOnlyAtLineStartOutsideCode() throws {
        for source in ["текст /", "https://host/", "\\/", "```\n/task\n```", "~~~\n/\n~~~"] {
            let offset = (source as NSString).range(of: "/").location + 1
            XCTAssertNil(MarkdownCommandContext(source: source, selection: NSRange(location: offset, length: 0)), source)
        }
        XCTAssertNil(MarkdownCommandContext(source: "/task", selection: NSRange(location: 0, length: 5)))
        let context = try XCTUnwrap(MarkdownCommandContext(source: "📝\n  /зада", selection: NSRange(location: 10, length: 0)))
        XCTAssertEqual(context.query, "зада")
        XCTAssertEqual(context.range, NSRange(location: 5, length: 5))
        XCTAssertEqual(context.indentation, "  ")
    }

    func testFilteringRussianEnglishAndEmptyResults() {
        XCTAssertEqual(MarkdownCommand.matching(""), MarkdownCommand.allCases)
        XCTAssertEqual(MarkdownCommand.matching("CHECK"), [.task])
        XCTAssertEqual(MarkdownCommand.matching("зада"), [.task])
        XCTAssertEqual(MarkdownCommand.matching("heading 2"), [.heading2])
        XCTAssertEqual(MarkdownCommand.matching("несуществующее"), [])
    }

    func testBlockCommandsPreserveIndentationSuffixAndOtherLines() throws {
        for command in MarkdownCommand.allCases where command != .codeBlock {
            let source = "До\n\t/командаТекст\nПосле"
            let caret = (source as NSString).range(of: "Текст").location
            let context = try XCTUnwrap(MarkdownCommandContext(source: source, selection: NSRange(location: caret, length: 0)))
            let edit = context.edit(for: command, in: source)
            let result = (source as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
            XCTAssertEqual(result, "До\n\t" + command.marker + " Текст\nПосле")
            XCTAssertEqual(edit.selection.location, ("До\n\t" + command.marker + " " as NSString).length)
        }
    }

    func testCodeBlockKeepsSuffixInsideFenceAndPositionsCaret() throws {
        let source = "До\n  /code📝\nПосле"
        let caret = (source as NSString).range(of: "📝").location
        let context = try XCTUnwrap(MarkdownCommandContext(source: source, selection: NSRange(location: caret, length: 0)))
        let edit = context.edit(for: .codeBlock, in: source)
        let result = (source as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        XCTAssertEqual(result, "До\n  ```\n  📝\n  ```\nПосле")
        XCTAssertEqual(edit.selection, NSRange(location: ("До\n  ```\n  " as NSString).length, length: 0))
        XCTAssertEqual(MarkdownDocument(result).lines.filter { $0.isCodeFence }.count, 2)
    }
}
