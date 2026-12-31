import Foundation
import XCTest
@testable import NotesCore

final class MarkdownDocumentTests: XCTestCase {
    func testTasksPreserveUTF16SourceAndOnlyToggleOneStateCharacter() throws {
        let source = "📝 Мысли\r\n  > - [ ] Купить чай ☕️\r\n+ [X] Сделано\n* [x] Third\n"
        let document = MarkdownDocument(source)
        XCTAssertEqual(document.source, source)
        XCTAssertEqual(document.tasks.count, 3)
        let task = try XCTUnwrap(document.tasks.first)
        XCTAssertEqual((source as NSString).substring(with: task.prefixRange), "- [ ] ")
        XCTAssertEqual((source as NSString).substring(with: task.stateRange), " ")
        XCTAssertEqual((source as NSString).substring(with: task.contentRange), "Купить чай ☕️")
        XCTAssertEqual(document.togglingTask(atUTF16Offset: task.stateRange.location), source.replacingOccurrences(of: "[ ]", with: "[x]"))
        XCTAssertNil(document.togglingTask(atUTF16Offset: task.contentRange.location))
        let checked = document.tasks[1]
        XCTAssertTrue(checked.isChecked)
        XCTAssertEqual(MarkdownDocument(try XCTUnwrap(document.togglingTask(atUTF16Offset: checked.stateRange.location))).tasks[1].isChecked, false)
        XCTAssertEqual(document.lines.last?.fullRange, NSRange(location: (source as NSString).length, length: 0))
    }

    func testFencesExcludeTasksAndInlineMarkupUntilMatchingClose() {
        let source = "~~~~md\n- [ ] literal **bold**\n~~~\n- [x] also literal\n~~~~\n- [ ] real\n```swift\n`**not emphasis**`\n```\n"
        let document = MarkdownDocument(source)
        XCTAssertEqual(document.tasks.count, 1)
        XCTAssertEqual((source as NSString).substring(with: document.tasks[0].contentRange), "real")
        XCTAssertTrue(document.spans.isEmpty)
        XCTAssertEqual(document.lines.filter(\.isCodeFence).count, 4)
        XCTAssertTrue(document.lines[2].isCodeBlock)
        XCTAssertFalse(document.lines[2].isCodeFence)
    }

    func testBlockPrefixesAndClosingHeadingMarkersHaveExactRanges() throws {
        let source = "  > ## Заголовок **жирный** ##\n  7. [x] Item\n- Plain\n#not-heading\n"
        let document = MarkdownDocument(source)
        let heading = document.lines[0]
        XCTAssertEqual(heading.headingLevel, 2)
        XCTAssertEqual(heading.quoteDepth, 1)
        XCTAssertEqual((source as NSString).substring(with: heading.textRange), "Заголовок **жирный**")
        XCTAssertEqual(heading.syntaxRanges.map { (source as NSString).substring(with: $0) }, ["> ", "## ", " ##"])
        XCTAssertEqual(document.lines[1].listKind, .ordered(7))
        XCTAssertEqual(document.lines[2].listKind, .unordered)
        XCTAssertNil(document.lines[3].headingLevel)
        let bold = try XCTUnwrap(document.spans.first(where: { $0.kind == .strong }))
        XCTAssertEqual((source as NSString).substring(with: bold.contentRange), "жирный")
    }

    func testCodeProtectsLiteralMarkersAndEmphasisCanContainCode() {
        let source = "`**literal**` **bold `code`** ``a ` b``"
        let document = MarkdownDocument(source)
        XCTAssertEqual(document.spans.filter { $0.kind == .code }.count, 3)
        let strong = document.spans.filter { $0.kind == .strong }
        XCTAssertEqual(strong.count, 1)
        XCTAssertEqual((source as NSString).substring(with: strong[0].contentRange), "bold `code`")
        XCTAssertFalse(document.spans.contains { (source as NSString).substring(with: $0.contentRange) == "literal" })
    }

    func testAdjacentAndNestedDelimitersAndIncompleteInputStaySourcePreserving() {
        let source = "**one** **two** ***both*** ~~gone~~ _yes_ snake_case \\*literal* **unfinished"
        let document = MarkdownDocument(source)
        XCTAssertEqual(document.source, source)
        let strongTexts = document.spans.filter { $0.kind == .strong }.map { (source as NSString).substring(with: $0.contentRange) }
        XCTAssertEqual(strongTexts, ["one", "two", "both"])
        XCTAssertTrue(document.spans.contains { $0.kind == .emphasis && (source as NSString).substring(with: $0.contentRange) == "yes" })
        XCTAssertTrue(document.spans.contains { $0.kind == .strikethrough && (source as NSString).substring(with: $0.contentRange) == "gone" })
        XCTAssertFalse(document.spans.contains { (source as NSString).substring(with: $0.contentRange) == "case" })
        XCTAssertFalse(document.spans.contains { (source as NSString).substring(with: $0.contentRange) == "unfinished" })
    }

    func testAmbiguousAdjacentStrongRunsFollowTheRuleOfThree() {
        let source = "**one****two**"
        let strong = MarkdownDocument(source).spans.filter { $0.kind == .strong }
        XCTAssertEqual(strong.map { (source as NSString).substring(with: $0.contentRange) }, ["one****two"])
    }

    func testEmojiPunctuationSupportsUnderscoreEmphasisWithoutBreakingUTF16Ranges() {
        let source = "😀_hello_😀 and 🫖__чай__🫖"
        let document = MarkdownDocument(source)
        XCTAssertEqual(document.spans.map { (source as NSString).substring(with: $0.contentRange) }, ["hello", "чай"])
        XCTAssertEqual(document.spans.map(\.kind), [.emphasis, .strong])
    }

    func testFencesKeepLiteralQuotesAndEndWithTheirQuoteContainer() {
        let source = "```\n> literal\n```\n> ```\n> > also literal\n- [ ] outside\n"
        let document = MarkdownDocument(source)
        XCTAssertEqual(document.lines[1].quoteDepth, 0)
        XCTAssertTrue(document.lines[1].syntaxRanges.isEmpty)
        XCTAssertEqual(document.lines[4].quoteDepth, 1)
        XCTAssertEqual(document.lines[4].syntaxRanges.map { (source as NSString).substring(with: $0) }, ["> "])
        XCTAssertEqual((source as NSString).substring(with: document.lines[4].textRange), "> also literal")
        XCTAssertEqual(document.tasks.count, 1)
        XCTAssertFalse(document.lines[5].isCodeBlock)
    }

    func testEmptyHeadingsHideClosingMarkers() {
        let source = "# ###\n## ##  \n###\n"
        let document = MarkdownDocument(source)
        XCTAssertEqual(document.lines.prefix(3).map(\.headingLevel), [1, 2, 3])
        XCTAssertTrue(document.lines.prefix(3).allSatisfy { $0.textRange.length == 0 })
    }

    func testLinksKeepBalancedDestinationAndExcludeUnsafeSchemes() throws {
        let source = "[**Label**](https://example.com/a_(b) \"Title\") [File](file:///tmp/note) [Run](javascript:alert(1))"
        let document = MarkdownDocument(source)
        let links = document.spans.compactMap { span -> (MarkdownSpan, URL)? in
            if case .link(let url) = span.kind { return (span, url) }
            return nil
        }
        XCTAssertEqual(links.count, 1)
        let link = try XCTUnwrap(links.first)
        XCTAssertEqual(link.1.absoluteString, "https://example.com/a_(b)")
        XCTAssertEqual((source as NSString).substring(with: link.0.contentRange), "**Label**")
        XCTAssertEqual(link.0.syntaxRanges.map { (source as NSString).substring(with: $0) }, ["[", "](https://example.com/a_(b) \"Title\")"])
        XCTAssertTrue(document.spans.contains { $0.kind == .strong && (source as NSString).substring(with: $0.contentRange) == "Label" })
    }

    func testLinkLabelsContainCodeAndKeepTheirDelimitersIndependent() {
        let source = "[a `]`](https://example.com/`literal`) **[outer](https://example.com)** [**broken](https://example.com)**"
        let document = MarkdownDocument(source)
        let links = document.spans.filter { if case .link = $0.kind { return true }; return false }
        XCTAssertEqual(links.count, 3)
        XCTAssertEqual(document.spans.filter { $0.kind == .code }.map { (source as NSString).substring(with: $0.contentRange) }, ["]"])
        XCTAssertEqual(document.spans.filter { $0.kind == .strong }.map { (source as NSString).substring(with: $0.contentRange) }, ["[outer](https://example.com)"])
    }

    func testEveryPartialEditHasSafeRangesAndTaskHitTestingStaysInPrefix() {
        let source = "> ## 📝 **bold _inner_** ##\r\n> - [ ] [чай `]`](https://example.com/a_(b))\r\n> ```swift\n> **literal**\n> ```\n"
        for end in Array(source.indices) + [source.endIndex] {
            let partial = String(source[..<end])
            let document = MarkdownDocument(partial)
            let ranges = document.lines.flatMap { [$0.fullRange, $0.contentRange, $0.textRange] + $0.syntaxRanges }
                + document.spans.flatMap { [$0.contentRange] + $0.syntaxRanges }
                + document.tasks.flatMap { [$0.prefixRange, $0.stateRange, $0.lineRange, $0.contentRange] }
            for range in ranges {
                XCTAssertGreaterThanOrEqual(range.location, 0)
                XCTAssertLessThanOrEqual(NSMaxRange(range), (partial as NSString).length)
                XCTAssertNotNil(Range(range, in: partial))
            }
        }

        let taskDocument = MarkdownDocument("📝\n- [ ]\n")
        let task = taskDocument.tasks[0]
        XCTAssertNotNil(taskDocument.togglingTask(atUTF16Offset: task.prefixRange.location))
        XCTAssertNil(taskDocument.togglingTask(atUTF16Offset: task.prefixRange.location - 1))
        XCTAssertNil(taskDocument.togglingTask(atUTF16Offset: NSMaxRange(task.prefixRange)))
        XCTAssertNil(taskDocument.togglingTask(atUTF16Offset: -1))
        XCTAssertNil(taskDocument.togglingTask(atUTF16Offset: Int.max))
    }

    func testEveryRangeFallsOnOriginalUTF16OffsetsAndEmptyDocumentHasOneLine() {
        XCTAssertEqual(MarkdownDocument("").lines.count, 1)
        let source = "👩🏽‍💻 **é é**\n> - [ ] 🫖\n"
        let document = MarkdownDocument(source)
        let string = source as NSString
        let ranges = document.lines.flatMap { [$0.fullRange, $0.contentRange, $0.textRange] + $0.syntaxRanges }
            + document.spans.flatMap { [$0.contentRange] + $0.syntaxRanges }
            + document.tasks.flatMap { [$0.prefixRange, $0.stateRange, $0.lineRange, $0.contentRange] }
        for range in ranges {
            XCTAssertLessThanOrEqual(NSMaxRange(range), string.length)
            XCTAssertNotNil(Range(range, in: source))
        }
        XCTAssertEqual(document.lines.map { string.substring(with: $0.fullRange) }.joined(), source)
    }
}
