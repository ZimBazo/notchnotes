import Foundation

public enum MarkdownCommand: String, CaseIterable {
    case heading1, heading2, heading3, task, unorderedList, orderedList, quote, codeBlock

    public var title: String {
        switch self {
        case .heading1: return "Заголовок 1"
        case .heading2: return "Заголовок 2"
        case .heading3: return "Заголовок 3"
        case .task: return "Задача"
        case .unorderedList: return "Маркированный список"
        case .orderedList: return "Нумерованный список"
        case .quote: return "Цитата"
        case .codeBlock: return "Блок кода"
        }
    }

    public var marker: String {
        switch self {
        case .heading1: return "#"
        case .heading2: return "##"
        case .heading3: return "###"
        case .task: return "- [ ]"
        case .unorderedList: return "-"
        case .orderedList: return "1."
        case .quote: return ">"
        case .codeBlock: return "```"
        }
    }

    public static func matching(_ query: String) -> [Self] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        return allCases.filter { command in
            let searchable = (command.title + " " + command.aliases + " " + command.marker).lowercased()
            return words.allSatisfy { searchable.contains($0) }
        }
    }

    private var aliases: String {
        switch self {
        case .heading1: return "heading title h1 заг 1"
        case .heading2: return "heading title h2 заг 2"
        case .heading3: return "heading title h3 заг 3"
        case .task: return "task todo checkbox check чекбокс задача список дел"
        case .unorderedList: return "bullet unordered list список"
        case .orderedList: return "number ordered list список"
        case .quote: return "quote blockquote цитата"
        case .codeBlock: return "code fence код"
        }
    }
}

public struct MarkdownCommandEdit: Equatable {
    public let range: NSRange
    public let replacement: String
    public let selection: NSRange
}

/// A slash command is offered only after indentation at the start of a non-code line.
public struct MarkdownCommandContext: Equatable {
    public let range: NSRange
    public let query: String
    public let lineRange: NSRange
    public let indentation: String

    public init?(source: String, selection: NSRange) {
        let text = source as NSString
        guard selection.length == 0, selection.location <= text.length,
              let line = MarkdownDocument(source).lines.first(where: {
                  selection.location >= $0.contentRange.location && selection.location <= NSMaxRange($0.contentRange)
              }), !line.isCodeBlock else { return nil }
        let prefix = text.substring(with: NSRange(location: line.contentRange.location,
                                                  length: selection.location - line.contentRange.location))
        let indentation = String(prefix.prefix { $0 == " " || $0 == "\t" })
        let command = String(prefix.dropFirst(indentation.count))
        guard command.hasPrefix("/"), !command.dropFirst().contains("/") else { return nil }
        let query = String(command.dropFirst())
        self.query = query
        self.indentation = indentation
        self.lineRange = line.contentRange
        self.range = NSRange(location: line.contentRange.location + (indentation as NSString).length,
                             length: (command as NSString).length)
    }

    public func edit(for command: MarkdownCommand, in source: String) -> MarkdownCommandEdit {
        if command == .codeBlock {
            let suffixRange = NSRange(location: NSMaxRange(range), length: NSMaxRange(lineRange) - NSMaxRange(range))
            let suffix = (source as NSString).substring(with: suffixRange)
            let opening = "```\n" + indentation
            return MarkdownCommandEdit(
                range: NSRange(location: range.location, length: NSMaxRange(lineRange) - range.location),
                replacement: opening + suffix + "\n" + indentation + "```",
                selection: NSRange(location: range.location + (opening as NSString).length, length: 0)
            )
        }
        let replacement = command.marker + " "
        return MarkdownCommandEdit(range: range, replacement: replacement,
                                   selection: NSRange(location: range.location + (replacement as NSString).length, length: 0))
    }
}
