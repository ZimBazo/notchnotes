import AppKit
import XCTest
@testable import NotesCore

@MainActor
final class MarkdownRendererTests: XCTestCase {
    func testDocumentZoomScalesTypographyAndSpacingWithoutChangingTaskLocations() throws {
        let source = "# Heading\n\nBody **bold** and `code`\n\n- [ ] Tea\n  - Child\n\n> Quote"
        let regular = MarkdownRenderer.render(source)
        let large = MarkdownRenderer.render(source, bodyFontSize: 32)
        XCTAssertEqual(large.string, regular.string)
        for text in ["Heading", "Body", "bold", "code", "Tea", "Child", "Quote"] {
            XCTAssertEqual(try font(for: text, in: large).pointSize,
                           try font(for: text, in: regular).pointSize * 2, accuracy: 0.01, text)
            XCTAssertEqual(try paragraph(for: text, in: large).lineSpacing,
                           try paragraph(for: text, in: regular).lineSpacing * 2, accuracy: 0.01, text)
        }
        XCTAssertEqual(try paragraph(for: "Tea", in: large).headIndent,
                       try paragraph(for: "Tea", in: regular).headIndent * 2, accuracy: 0.01)
        XCTAssertEqual(taskMarkers(in: large).map(\.sourceLocation), taskMarkers(in: regular).map(\.sourceLocation))
        XCTAssertEqual(taskMarkers(in: large).map(\.label), ["Tea"])
        XCTAssertEqual(try font(for: "Body", in: MarkdownRenderer.render(source, bodyFontSize: .nan)).pointSize, 16)
    }

    func testHeadingsAndParagraphsHaveReadableBoundariesAndInlineStyles() throws {
        let result = MarkdownRenderer.render("# Heading **bold**\n\nA *word* and ~~gone~~.")
        XCTAssertEqual(result.string, "Heading bold\n\nA word and gone.")
        let headingFont = try font(for: "Heading", in: result)
        let bodyFont = try font(for: "A word", in: result)
        XCTAssertGreaterThan(headingFont.pointSize, bodyFont.pointSize)
        XCTAssertTrue(NSFontManager.shared.traits(of: try font(for: "bold", in: result)).contains(.boldFontMask))
        XCTAssertTrue(NSFontManager.shared.traits(of: try font(for: "word", in: result)).contains(.italicFontMask))
        let struckRange = (result.string as NSString).range(of: "gone")
        XCTAssertEqual(result.attribute(.strikethroughStyle, at: struckRange.location, effectiveRange: nil) as? Int, NSUnderlineStyle.single.rawValue)
    }

    func testNestedAndOrderedListsPreserveMarkersIndentationAndOrder() throws {
        let result = MarkdownRenderer.render("- One\n- Two\n  - Child\n\n7. Seven\n8. Eight")
        XCTAssertEqual(result.string, "•\tOne\n•\tTwo\n•\tChild\n7.\tSeven\n8.\tEight")
        let parent = try paragraph(for: "Two", in: result)
        let child = try paragraph(for: "Child", in: result)
        XCTAssertGreaterThan(child.headIndent, parent.headIndent)
        XCTAssertGreaterThan(child.firstLineHeadIndent, parent.firstLineHeadIndent)
    }

    func testCodeIsLiteralAndMonospacedWhileQuotesAreIndented() throws {
        let result = MarkdownRenderer.render("Text `inline`\n\n```swift\nlet x = \"**literal**\"\nlet y = 2\n```\n\n> Quoted *word*")
        XCTAssertEqual(result.string, "Text inline\n\nlet x = \"**literal**\"\nlet y = 2\n\nQuoted word")
        XCTAssertTrue(try font(for: "inline", in: result).fontDescriptor.symbolicTraits.contains(.monoSpace))
        XCTAssertTrue(try font(for: "let x", in: result).fontDescriptor.symbolicTraits.contains(.monoSpace))
        XCTAssertGreaterThan(try paragraph(for: "Quoted", in: result).headIndent, 0)
    }

    func testOnlySafeLinksAreInteractiveAndImagesDoNotCreateAttachments() {
        let result = MarkdownRenderer.render("[Web](https://example.com) [Mail](mailto:me@example.com) [File](file:///etc/passwd) [Run](javascript:alert(1)) ![Alt](https://example.com/image.png)")
        XCTAssertEqual(result.string, "Web Mail File Run Alt")
        for text in ["Web", "Mail"] {
            let range = (result.string as NSString).range(of: text)
            XCTAssertNotNil(result.attribute(.link, at: range.location, effectiveRange: nil))
            XCTAssertNotNil(result.attribute(.underlineStyle, at: range.location, effectiveRange: nil))
        }
        for text in ["File", "Run", "Alt"] {
            let range = (result.string as NSString).range(of: text)
            XCTAssertNil(result.attribute(.link, at: range.location, effectiveRange: nil))
            XCTAssertNil(result.attribute(.attachment, at: range.location, effectiveRange: nil))
        }
    }

    func testEmptyWhitespaceAndIncompleteMarkupStayReadable() {
        XCTAssertEqual(MarkdownRenderer.render("").string, "")
        XCTAssertEqual(MarkdownRenderer.render(" \n\t ").string, " \n\t ")
        XCTAssertEqual(MarkdownRenderer.render("**unclosed").string, "**unclosed")
        XCTAssertEqual(MarkdownRenderer.render("<b>Plain HTML</b>").string, "<b>Plain HTML</b>")
    }

    func testHardLineBreaksAndTableCellsDoNotMerge() {
        XCTAssertEqual(MarkdownRenderer.render("First  \nSecond").string, "First\nSecond")
        let table = MarkdownRenderer.render("| A | B |\n|---|---|\n| c | d |")
        XCTAssertEqual(table.string, "A\tB\nc\td")
    }

    func testTasksRenderAsCheckboxesWithStatesAndInlineFormatting() throws {
        let source = "- [ ] Buy **tea**\n- [x] Finished *today*\n3. [X] Reviewed\n4. Ordinary item"
        let result = MarkdownRenderer.render(source)
        XCTAssertEqual(result.string, "☐\tBuy tea\n☑\tFinished today\n☑\tReviewed\n4.\tOrdinary item")

        let markers = taskMarkers(in: result)
        XCTAssertEqual(markers.count, 3)
        XCTAssertEqual(markers.map(\.checked), [false, true, true])
        XCTAssertEqual(markers.map(\.label), ["Buy **tea**", "Finished *today*", "Reviewed"])
        XCTAssertTrue(markers.allSatisfy { $0.range.length == 1 })
        XCTAssertTrue(NSFontManager.shared.traits(of: try font(for: "tea", in: result)).contains(.boldFontMask))
        XCTAssertTrue(NSFontManager.shared.traits(of: try font(for: "today", in: result)).contains(.italicFontMask))

        let uncheckedText = (result.string as NSString).range(of: "Buy tea")
        let checkedText = (result.string as NSString).range(of: "Finished today")
        XCTAssertNil(result.attribute(.strikethroughStyle, at: uncheckedText.location, effectiveRange: nil))
        XCTAssertEqual(result.attribute(.strikethroughStyle, at: checkedText.location, effectiveRange: nil) as? Int,
                       NSUnderlineStyle.single.rawValue)
    }

    func testDuplicateTaskLabelsMapToTheirOwnSourceMarkers() throws {
        let source = "- [ ] Repeat\n- [x] Repeat\n- [ ] Repeat"
        let markers = taskMarkers(in: MarkdownRenderer.render(source))
        let tasks = MarkdownDocument(source).tasks
        XCTAssertEqual(markers.map(\.sourceLocation), tasks.map(\.stateRange.location))
        XCTAssertEqual(Set(markers.map(\.sourceLocation)).count, 3)

        let secondMarker = try XCTUnwrap(markers.dropFirst().first)
        XCTAssertEqual(MarkdownDocument(source).togglingTask(atUTF16Offset: secondMarker.sourceLocation),
                       "- [ ] Repeat\n- [ ] Repeat\n- [ ] Repeat")
    }

    func testTaskLocationsUseUTF16AfterUnicodeText() throws {
        let source = "# 📝 Заметки\n\n- [ ] Купить чай ☕️\n- [X] 👩🏽‍💻 Проверить"
        let result = MarkdownRenderer.render(source)
        let markers = taskMarkers(in: result)
        let expectedStateLocations = ["[ ]", "[X]"].map { (source as NSString).range(of: $0).location + 1 }
        XCTAssertEqual(result.string, "📝 Заметки\n\n☐\tКупить чай ☕️\n☑\t👩🏽‍💻 Проверить")
        XCTAssertEqual(markers.map(\.sourceLocation), expectedStateLocations)
        let checkedMarker = try XCTUnwrap(markers.last)
        XCTAssertEqual(MarkdownDocument(source).togglingTask(atUTF16Offset: checkedMarker.sourceLocation),
                       "# 📝 Заметки\n\n- [ ] Купить чай ☕️\n- [ ] 👩🏽‍💻 Проверить")
    }

    func testTaskSyntaxInCodeAndEscapedTextDoesNotCreateCheckboxes() throws {
        let source = "`- [ ] inline`\n\n```markdown\n- [x] fenced\n```\n\n    - [ ] indented\n\n- `[ ] code label`\n- \\[ ] escaped\n- [ ] Real"
        let result = MarkdownRenderer.render(source)
        let markers = taskMarkers(in: result)
        XCTAssertEqual(markers.count, 1)
        XCTAssertEqual(markers.first?.label, "Real")
        for literal in ["- [ ] inline", "- [x] fenced", "- [ ] indented", "[ ] code label", "[ ] escaped"] {
            let range = (result.string as NSString).range(of: literal)
            XCTAssertNotEqual(range.location, NSNotFound, literal)
            if range.location != NSNotFound {
                XCTAssertNil(result.attribute(.markdownTaskSourceLocation, at: range.location, effectiveRange: nil), literal)
            }
        }
        XCTAssertTrue(try font(for: "[ ] code label", in: result).fontDescriptor.symbolicTraits.contains(.monoSpace))
    }

    private struct TaskMarker {
        let range: NSRange
        let sourceLocation: Int
        let checked: Bool
        let label: String
    }

    private func taskMarkers(in result: NSAttributedString) -> [TaskMarker] {
        var markers: [TaskMarker] = []
        result.enumerateAttribute(.markdownTaskSourceLocation,
                                  in: NSRange(location: 0, length: result.length)) { value, range, _ in
            guard let sourceLocation = value as? Int else { return }
            markers.append(TaskMarker(
                range: range,
                sourceLocation: sourceLocation,
                checked: result.attribute(.markdownTaskChecked, at: range.location, effectiveRange: nil) as? Bool ?? false,
                label: result.attribute(.markdownTaskLabel, at: range.location, effectiveRange: nil) as? String ?? ""
            ))
        }
        return markers
    }

    private func font(for text: String, in result: NSAttributedString) throws -> NSFont {
        let range = (result.string as NSString).range(of: text)
        XCTAssertNotEqual(range.location, NSNotFound)
        return try XCTUnwrap(result.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont)
    }

    private func paragraph(for text: String, in result: NSAttributedString) throws -> NSParagraphStyle {
        let range = (result.string as NSString).range(of: text)
        XCTAssertNotEqual(range.location, NSNotFound)
        return try XCTUnwrap(result.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle)
    }
}
