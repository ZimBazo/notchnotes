import Foundation

public struct Note: Codable, Identifiable, Equatable {
    public static let scratchpadID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    public let id: UUID
    public var body: String
    public let createdAt: Date
    public var updatedAt: Date
    public let isScratchpad: Bool
    public var isPinned: Bool

    public init(
        id: UUID = UUID(),
        body: String = "",
        createdAt: Date = Date(),
        updatedAt: Date? = nil,
        isScratchpad: Bool = false,
        isPinned: Bool = false
    ) {
        self.id = id
        self.body = body
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.isScratchpad = isScratchpad
        self.isPinned = isPinned
    }

    private enum CodingKeys: String, CodingKey {
        case id, body, createdAt, updatedAt, isScratchpad, isPinned
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        body = try values.decode(String.self, forKey: .body)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
        isScratchpad = try values.decode(Bool.self, forKey: .isScratchpad)
        isPinned = try values.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
    }

    public var title: String {
        if isScratchpad { return "Блокнот" }

        let document = MarkdownDocument(body)
        let source = body as NSString
        for line in document.lines where !line.isCodeFence {
            var text = source.substring(with: line.textRange)
            if !line.isCodeBlock {
                let rawLine = source.substring(with: line.contentRange)
                let block = try? AttributedString(markdown: rawLine, options: .init(
                    interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible
                ))
                // Empty list markers, thematic breaks and other syntax-only
                // lines should not become the note's title.
                if block?.characters.isEmpty == true { continue }

                let isIndentedCode = block?.runs.contains { run in
                    run.presentationIntent?.components.contains { component in
                        if case .codeBlock = component.kind { return true }
                        return false
                    } == true
                } == true
                if isIndentedCode, let block {
                    text = String(block.characters)
                } else {
                    if Self.isThematicBreak(line, in: source) { continue }
                    if let inline = try? AttributedString(markdown: text, options: .init(
                        interpretedSyntax: .inlineOnlyPreservingWhitespace,
                        failurePolicy: .returnPartiallyParsedIfPossible
                    )) {
                        text = String(inline.characters)
                    }
                }
            }
            let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty { return title }
        }
        return "Новая заметка"
    }

    private static func isThematicBreak(_ line: MarkdownLine, in source: NSString) -> Bool {
        let start = line.syntaxRanges.prefix(line.quoteDepth).last.map(NSMaxRange) ?? line.contentRange.location
        let range = NSRange(location: start, length: NSMaxRange(line.contentRange) - start)
        let markers = source.substring(with: range).filter { $0 != " " && $0 != "\t" }
        guard markers.count >= 3, let marker = markers.first, "-*_".contains(marker) else { return false }
        return markers.allSatisfy { $0 == marker }
    }

    static func scratchpad() -> Note {
        Note(id: scratchpadID, isScratchpad: true)
    }
}
