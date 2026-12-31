import XCTest
@testable import NotesCore

final class NoteTitleTests: XCTestCase {
    func testHeadingsAndQuotePrefixesDoNotAppearInTitles() {
        XCTAssertEqual(Note(body: "# Заголовок\nТекст заметки").title, "Заголовок")
        XCTAssertEqual(Note(body: "  > ## **Важный** заголовок ##").title, "Важный заголовок")
        XCTAssertEqual(Note(body: "> > Цитата").title, "Цитата")
    }

    func testListAndTaskTitlesUseTheirVisibleLabels() {
        for marker in ["- [ ]", "+ [x]", "* [X]", "7. [ ]", "2) [x]"] {
            XCTAssertEqual(Note(body: "\(marker) Купить **чай**").title, "Купить чай", marker)
        }
        XCTAssertEqual(Note(body: "- Обычный пункт").title, "Обычный пункт")
        XCTAssertEqual(Note(body: "> 3. _Пункт_ списка").title, "Пункт списка")
    }

    func testInlineFormattingAndLinksUseVisibleText() {
        let body = "**Важное** _дело_ ~~готово~~ `C#` [ссылка](https://example.com)"
        XCTAssertEqual(Note(body: body).title, "Важное дело готово C# ссылка")
        XCTAssertEqual(Note(body: "***Жирный курсив*** и [**метка**](https://example.com/a_(b))").title,
                       "Жирный курсив и метка")
    }

    func testUnicodeAndLineEndingsPreserveTheTitle() {
        let title = "👩🏽‍💻 Мысли о чае ☕️ и é"
        XCTAssertEqual(Note(body: "\r\n\t\r\n> # **\(title)**\r\nЕщё текст").title, title)
        XCTAssertEqual(Note(body: "\u{2028}## 🫖 Чай\u{2029}Текст").title, "🫖 Чай")
    }

    func testLiteralHashesAndEscapedFormattingArePreserved() {
        XCTAssertEqual(Note(body: "C# и F#").title, "C# и F#")
        XCTAssertEqual(Note(body: "# C# и F# ##").title, "C# и F#")
        XCTAssertEqual(Note(body: "#not-heading").title, "#not-heading")
        XCTAssertEqual(Note(body: "####### literal").title, "####### literal")
        XCTAssertEqual(Note(body: ##"\# Заголовок \*без выделения\*"##).title, "# Заголовок *без выделения*")
        XCTAssertEqual(Note(body: ##"## \# Метка \[текст\]"##).title, "# Метка [текст]")
    }

    func testInlineAndBlockCodeKeepTheirLiteralMarkdown() {
        let literal = "# **literal** [link](https://example.com)"
        XCTAssertEqual(Note(body: "`\(literal)`").title, literal)
        XCTAssertEqual(Note(body: "```markdown\n\(literal)\n```").title, literal)
        XCTAssertEqual(Note(body: "> ```markdown\n> \(literal)\n> ```").title, literal)
        XCTAssertEqual(Note(body: "    \(literal)").title, literal)
        XCTAssertEqual(Note(body: "```\n***\n```").title, "***")
        XCTAssertEqual(Note(body: "    ---").title, "---")
    }

    func testEmptySyntaxAndFencesAreSkippedBeforeVisibleContent() {
        let body = "\n#\n## ##\n>\n- [ ]\n-\n1.\n---\n* * *\n> _ _ _\n```swift\n```\n## **Настоящий заголовок**"
        XCTAssertEqual(Note(body: body).title, "Настоящий заголовок")
    }

    func testEmptyNotesUseTheDefaultTitleAndScratchpadKeepsItsName() {
        for body in ["", " \t\r\n", "#\n- [ ]\n```swift\n```\n"] {
            XCTAssertEqual(Note(body: body).title, "Новая заметка")
        }
        XCTAssertEqual(Note(body: "# Другое имя", isScratchpad: true).title, "Блокнот")
        XCTAssertEqual(Note(isScratchpad: true).title, "Блокнот")
    }
}
