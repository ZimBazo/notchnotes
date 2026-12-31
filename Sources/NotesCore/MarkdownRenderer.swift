import AppKit
import Foundation

public extension NSAttributedString.Key {
    static let markdownTaskSourceLocation = NSAttributedString.Key("NotchNotes.markdownTaskSourceLocation")
    static let markdownTaskChecked = NSAttributedString.Key("NotchNotes.markdownTaskChecked")
    static let markdownTaskLabel = NSAttributedString.Key("NotchNotes.markdownTaskLabel")
}

public enum MarkdownRenderer {
    public static func render(_ source: String, bodyFontSize: CGFloat = 16) -> NSAttributedString {
        let scale = (bodyFontSize.isFinite ? min(32, max(12, bodyFontSize)) : 16) / 16
        guard let parsed = try? AttributedString(
            markdown: source,
            options: .init(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible,
                           appliesSourcePositionAttributes: true)
        ), !parsed.characters.isEmpty else {
            return NSAttributedString(string: source, attributes: attributes(for: nil, inline: nil, link: nil, scale: scale))
        }

        let document = MarkdownDocument(source)
        var blocks: [Block] = []
        for run in parsed.runs {
            let intent = run.presentationIntent
            let fragment = Fragment(
                text: String(parsed[run.range].characters),
                inline: run.inlinePresentationIntent,
                link: run.link,
                sourceLocation: run.markdownSourcePosition.flatMap { NSRange($0, in: source)?.location }
            )
            if let last = blocks.indices.last, blocks[last].intent?.components.first?.identity == intent?.components.first?.identity {
                blocks[last].fragments.append(fragment)
            } else {
                blocks.append(Block(intent: intent, fragments: [fragment]))
            }
        }

        let result = NSMutableAttributedString(string: "")
        var markedListItems: Set<Int> = []
        for (index, block) in blocks.enumerated() {
            let baseAttributes = attributes(for: block.intent, inline: nil, link: nil, scale: scale)
            let task = task(in: block, document: document)
            if index > 0 {
                let separator = separator(between: blocks[index - 1].intent, and: block.intent)
                if separator == "\t" {
                    result.append(NSAttributedString(string: separator, attributes: baseAttributes))
                } else {
                    let trailingNewlines = result.string.reversed().prefix(while: { $0 == "\n" }).count
                    let requiredNewlines = max(0, separator.count - trailingNewlines)
                    result.append(NSAttributedString(string: String(repeating: "\n", count: requiredNewlines), attributes: baseAttributes))
                }
            }

            if let item = listItem(in: block.intent), markedListItems.insert(item.identity).inserted {
                if let task {
                    var markerAttributes = baseAttributes
                    markerAttributes[.markdownTaskSourceLocation] = task.stateRange.location
                    markerAttributes[.markdownTaskChecked] = task.isChecked
                    markerAttributes[.markdownTaskLabel] = (source as NSString).substring(with: task.contentRange)
                    result.append(NSAttributedString(string: task.isChecked ? "☑" : "☐", attributes: markerAttributes))
                    result.append(NSAttributedString(string: "\t", attributes: baseAttributes))
                } else {
                    let marker = item.isOrdered ? "\(item.ordinal).\t" : "•\t"
                    result.append(NSAttributedString(string: marker, attributes: baseAttributes))
                }
            }

            var prefixToSkip = task == nil ? 0 : taskPrefixLength(in: block)
            for fragment in block.fragments {
                let text = fragment.text as NSString
                let skipped = min(prefixToSkip, text.length)
                prefixToSkip -= skipped
                var fragmentAttributes = attributes(for: block.intent, inline: fragment.inline, link: fragment.link, scale: scale)
                if task?.isChecked == true {
                    fragmentAttributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                    fragmentAttributes[.foregroundColor] = NSColor(white: 0.58, alpha: 1)
                }
                result.append(NSAttributedString(
                    string: text.substring(from: skipped),
                    attributes: fragmentAttributes
                ))
            }
        }
        return result
    }

    private struct Fragment {
        let text: String
        let inline: InlinePresentationIntent?
        let link: URL?
        let sourceLocation: Int?
    }

    private struct Block {
        let intent: PresentationIntent?
        var fragments: [Fragment]
    }

    private struct ListItem {
        let identity: Int
        let ordinal: Int
        let isOrdered: Bool
    }

    private static func task(in block: Block, document: MarkdownDocument) -> MarkdownTask? {
        guard listItem(in: block.intent) != nil,
              let location = block.fragments.first?.sourceLocation else { return nil }
        return document.tasks.first { NSLocationInRange(location, $0.lineRange) }
    }

    private static func taskPrefixLength(in block: Block) -> Int {
        let text = block.fragments.map(\.text).joined() as NSString
        let expression = try! NSRegularExpression(pattern: #"^\[[ xX]\][\t ]*"#)
        return expression.firstMatch(in: text as String, range: NSRange(location: 0, length: text.length))?.range.length ?? 0
    }

    private static func listItem(in intent: PresentationIntent?) -> ListItem? {
        guard let components = intent?.components else { return nil }
        for (index, component) in components.enumerated() {
            guard case .listItem(let ordinal) = component.kind else { continue }
            let parent = components.dropFirst(index + 1).first
            let isOrdered = parent?.kind == .orderedList
            return ListItem(identity: component.identity, ordinal: ordinal, isOrdered: isOrdered)
        }
        return nil
    }

    private static func identity(of kind: (PresentationIntent.Kind) -> Bool, in intent: PresentationIntent?) -> Int? {
        intent?.components.first(where: { kind($0.kind) })?.identity
    }

    private static func separator(between previous: PresentationIntent?, and next: PresentationIntent?) -> String {
        let previousTable = identity(of: { if case .table = $0 { return true }; return false }, in: previous)
        let nextTable = identity(of: { if case .table = $0 { return true }; return false }, in: next)
        if let previousTable, previousTable == nextTable {
            let isRow: (PresentationIntent.Kind) -> Bool = {
                switch $0 {
                case .tableHeaderRow, .tableRow: return true
                default: return false
                }
            }
            return identity(of: isRow, in: previous) == identity(of: isRow, in: next) ? "\t" : "\n"
        }
        if listItem(in: previous) != nil, listItem(in: next) != nil {
            return "\n"
        }
        return "\n\n"
    }

    private static func attributes(
        for intent: PresentationIntent?,
        inline: InlinePresentationIntent?,
        link: URL?,
        scale: CGFloat
    ) -> [NSAttributedString.Key: Any] {
        let components = intent?.components ?? []
        var pointSize: CGFloat = 16
        var weight = NSFont.Weight.regular
        var isCode = inline?.contains(.code) == true
        var isQuote = false
        var quoteDepth = 0
        var listDepth = 0
        for component in components {
            switch component.kind {
            case .header(let level):
                pointSize = [26, 22, 20, 18, 17, 16][min(5, max(0, level - 1))]
                weight = .semibold
            case .codeBlock:
                isCode = true
                pointSize = 14
            case .blockQuote:
                isQuote = true
                quoteDepth += 1
            case .orderedList, .unorderedList:
                listDepth += 1
            case .tableHeaderRow:
                weight = .semibold
            default:
                break
            }
        }

        pointSize *= scale
        var font = isCode ? NSFont.monospacedSystemFont(ofSize: pointSize, weight: weight) : NSFont.systemFont(ofSize: pointSize, weight: weight)
        var traits: NSFontTraitMask = []
        if inline?.contains(.stronglyEmphasized) == true { traits.insert(.boldFontMask) }
        if inline?.contains(.emphasized) == true || isQuote { traits.insert(.italicFontMask) }
        if !traits.isEmpty { font = NSFontManager.shared.convert(font, toHaveTrait: traits) }

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = (isCode ? 3 : 5) * scale
        paragraph.lineBreakMode = isCode ? .byCharWrapping : .byWordWrapping
        let indentation = CGFloat(quoteDepth * 12 + max(0, listDepth - 1) * 18) * scale
        paragraph.firstLineHeadIndent = indentation
        paragraph.headIndent = indentation + (listDepth > 0 ? max(20, 22 * scale) : 0)
        paragraph.tabStops = [NSTextTab(textAlignment: .left, location: paragraph.headIndent)]
        paragraph.defaultTabInterval = 80 * scale

        var result: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(white: isQuote ? 0.72 : 0.92, alpha: 1),
            .paragraphStyle: paragraph
        ]
        if inline?.contains(.strikethrough) == true {
            result[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        if let link, let scheme = link.scheme?.lowercased(), ["https", "http", "mailto"].contains(scheme) {
            result[.link] = link
            result[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }
        return result
    }
}
