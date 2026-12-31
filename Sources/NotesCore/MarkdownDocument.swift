import Foundation

public enum MarkdownListKind: Equatable {
    case unordered
    case ordered(Int)
}

public struct MarkdownLine: Equatable {
    public let fullRange: NSRange
    public let contentRange: NSRange
    public let textRange: NSRange
    public let headingLevel: Int?
    public let quoteDepth: Int
    public let listKind: MarkdownListKind?
    public let isCodeBlock: Bool
    public let isCodeFence: Bool
    public let syntaxRanges: [NSRange]
}

public enum MarkdownSpanKind: Equatable {
    case strong
    case emphasis
    case strikethrough
    case code
    case link(URL)
}

public struct MarkdownSpan: Equatable {
    public let kind: MarkdownSpanKind
    public let contentRange: NSRange
    public let syntaxRanges: [NSRange]
}

public struct MarkdownTask: Equatable {
    public let prefixRange: NSRange
    public let stateRange: NSRange
    public let lineRange: NSRange
    public let contentRange: NSRange
    public let isChecked: Bool
}

/// Source ranges use UTF-16 offsets, matching NSTextView and NSString.
public struct MarkdownDocument {
    public let source: String
    public let lines: [MarkdownLine]
    public let spans: [MarkdownSpan]
    public let tasks: [MarkdownTask]

    public init(_ source: String) {
        self.source = source
        let units = Array(source.utf16)
        var parsedLines: [MarkdownLine] = []
        var parsedSpans: [MarkdownSpan] = []
        var parsedTasks: [MarkdownTask] = []
        var fence: Fence?

        for range in Self.lineRanges(in: units) {
            let end = NSMaxRange(range.content)
            var cursor = range.content.location
            Self.skipIndent(in: units, cursor: &cursor, end: end)
            var syntax: [NSRange] = []
            var quoteDepth = 0
            // A fence's quote prefix belongs to its container. Further `>`
            // characters inside the fence are literal code.
            let quoteLimit = fence?.quoteDepth ?? Int.max
            while cursor < end, units[cursor] == 62, quoteDepth < quoteLimit {
                let start = cursor
                cursor += 1
                if cursor < end, Self.isIndent(units[cursor]) { cursor += 1 }
                syntax.append(NSRange(location: start, length: cursor - start))
                quoteDepth += 1
                Self.skipIndent(in: units, cursor: &cursor, end: end)
            }

            if let active = fence, quoteDepth < active.quoteDepth { fence = nil }

            if let active = fence {
                let count = Self.runLength(in: units, at: cursor, end: end, matching: active.character)
                let trailing = cursor + count
                let closes = count >= active.count && units[trailing..<end].allSatisfy(Self.isIndent)
                parsedLines.append(MarkdownLine(
                    fullRange: range.full, contentRange: range.content,
                    textRange: NSRange(location: cursor, length: end - cursor),
                    headingLevel: nil, quoteDepth: quoteDepth, listKind: nil,
                    isCodeBlock: true, isCodeFence: closes,
                    syntaxRanges: closes ? syntax + [NSRange(location: cursor, length: end - cursor)] : syntax
                ))
                if closes { fence = nil }
                continue
            }

            if cursor < end, units[cursor] == 96 || units[cursor] == 126 {
                let character = units[cursor]
                let count = Self.runLength(in: units, at: cursor, end: end, matching: character)
                let isValidInfo = character != 96 || !units[(cursor + count)..<end].contains(96)
                if count >= 3, isValidInfo {
                    fence = Fence(character: character, count: count, quoteDepth: quoteDepth)
                    parsedLines.append(MarkdownLine(
                        fullRange: range.full, contentRange: range.content,
                        textRange: NSRange(location: cursor, length: end - cursor),
                        headingLevel: nil, quoteDepth: quoteDepth, listKind: nil,
                        isCodeBlock: true, isCodeFence: true,
                        syntaxRanges: syntax + [NSRange(location: cursor, length: end - cursor)]
                    ))
                    continue
                }
            }

            var headingLevel: Int?
            var listKind: MarkdownListKind?
            var textEnd = end
            let markerStart = cursor
            let hashes = Self.runLength(in: units, at: cursor, end: end, matching: 35)
            if (1...6).contains(hashes), cursor + hashes == end || Self.isIndent(units[cursor + hashes]) {
                headingLevel = hashes
                cursor += hashes
                Self.skipIndent(in: units, cursor: &cursor, end: end)
                syntax.append(NSRange(location: markerStart, length: cursor - markerStart))
                var closingEnd = end
                while closingEnd > cursor, Self.isIndent(units[closingEnd - 1]) { closingEnd -= 1 }
                var closingStart = closingEnd
                while closingStart > cursor, units[closingStart - 1] == 35 { closingStart -= 1 }
                if closingStart < closingEnd, closingStart == cursor || Self.isIndent(units[closingStart - 1]) {
                    while closingStart > cursor, Self.isIndent(units[closingStart - 1]) { closingStart -= 1 }
                    syntax.append(NSRange(location: closingStart, length: end - closingStart))
                    textEnd = closingStart
                }
            } else if let marker = Self.listMarker(in: units, at: cursor, end: end) {
                listKind = marker.kind
                cursor = marker.end
                if cursor + 2 < end, units[cursor] == 91, units[cursor + 2] == 93,
                   [UInt16(32), 120, 88].contains(units[cursor + 1]),
                   cursor + 3 == end || Self.isIndent(units[cursor + 3]) {
                    let stateOffset = cursor + 1
                    cursor += 3
                    Self.skipIndent(in: units, cursor: &cursor, end: end)
                    let prefix = NSRange(location: markerStart, length: cursor - markerStart)
                    syntax.append(prefix)
                    parsedTasks.append(MarkdownTask(
                        prefixRange: prefix,
                        stateRange: NSRange(location: stateOffset, length: 1),
                        lineRange: range.full,
                        contentRange: NSRange(location: cursor, length: end - cursor),
                        isChecked: units[stateOffset] != 32
                    ))
                } else {
                    syntax.append(NSRange(location: markerStart, length: cursor - markerStart))
                }
            }

            let textRange = NSRange(location: cursor, length: textEnd - cursor)
            parsedLines.append(MarkdownLine(
                fullRange: range.full, contentRange: range.content, textRange: textRange,
                headingLevel: headingLevel, quoteDepth: quoteDepth, listKind: listKind,
                isCodeBlock: false, isCodeFence: false, syntaxRanges: syntax
            ))
            parsedSpans.append(contentsOf: Self.inlineSpans(in: units, range: textRange))
        }

        lines = parsedLines
        spans = parsedSpans
        tasks = parsedTasks
    }

    /// Only an offset within the task's source prefix is treated as a checkbox hit.
    public func togglingTask(atUTF16Offset offset: Int) -> String? {
        guard let task = tasks.first(where: { NSLocationInRange(offset, $0.prefixRange) }) else { return nil }
        let result = NSMutableString(string: source)
        result.replaceCharacters(in: task.stateRange, with: task.isChecked ? " " : "x")
        return result as String
    }

    private struct Fence {
        let character: UInt16
        let count: Int
        let quoteDepth: Int
    }

    private static func lineRanges(in units: [UInt16]) -> [(full: NSRange, content: NSRange)] {
        var result: [(NSRange, NSRange)] = []
        var start = 0
        while start < units.count {
            var end = start
            while end < units.count, ![UInt16(10), 13, 0x2028, 0x2029].contains(units[end]) { end += 1 }
            var next = end
            if next < units.count {
                next += units[next] == 13 && next + 1 < units.count && units[next + 1] == 10 ? 2 : 1
            }
            result.append((NSRange(location: start, length: next - start), NSRange(location: start, length: end - start)))
            start = next
        }
        if units.isEmpty || [UInt16(10), 13, 0x2028, 0x2029].contains(units.last!) {
            result.append((NSRange(location: units.count, length: 0), NSRange(location: units.count, length: 0)))
        }
        return result
    }

    private static func isIndent(_ unit: UInt16) -> Bool { unit == 32 || unit == 9 }

    private static func skipIndent(in units: [UInt16], cursor: inout Int, end: Int) {
        while cursor < end, isIndent(units[cursor]) { cursor += 1 }
    }

    private static func runLength(in units: [UInt16], at start: Int, end: Int, matching character: UInt16) -> Int {
        var cursor = start
        while cursor < end, units[cursor] == character { cursor += 1 }
        return cursor - start
    }

    private static func listMarker(in units: [UInt16], at start: Int, end: Int) -> (kind: MarkdownListKind, end: Int)? {
        guard start < end else { return nil }
        var cursor = start
        let kind: MarkdownListKind
        if [UInt16(45), 43, 42].contains(units[cursor]) {
            kind = .unordered
            cursor += 1
        } else {
            while cursor < end, (48...57).contains(units[cursor]), cursor - start < 9 { cursor += 1 }
            guard cursor > start, cursor < end, units[cursor] == 46 || units[cursor] == 41,
                  let ordinal = Int(String(decoding: units[start..<cursor], as: UTF16.self)) else { return nil }
            kind = .ordered(ordinal)
            cursor += 1
        }
        guard cursor < end, isIndent(units[cursor]) else { return nil }
        skipIndent(in: units, cursor: &cursor, end: end)
        return (kind, cursor)
    }

    private struct Delimiter {
        let character: UInt16
        let start: Int
        var remaining: Int
        let canClose: Bool
    }

    private static func inlineSpans(in units: [UInt16], range: NSRange, allowsLinks: Bool = true) -> [MarkdownSpan] {
        let start = range.location
        let end = NSMaxRange(range)
        guard start < end else { return [] }
        var result: [MarkdownSpan] = []
        var protected = Set<Int>()
        var cursor = start

        while cursor < end {
            if units[cursor] == 96, !isEscaped(in: units, at: cursor, start: start) {
                let count = runLength(in: units, at: cursor, end: end, matching: 96)
                guard let match = codeSpanClosing(in: units, at: cursor, end: end) else {
                    cursor += count
                    continue
                }
                result.append(MarkdownSpan(
                    kind: .code,
                    contentRange: NSRange(location: cursor + count, length: match - cursor - count),
                    syntaxRanges: [NSRange(location: cursor, length: count), NSRange(location: match, length: count)]
                ))
                protected.formUnion(cursor..<(match + count))
                cursor = match + count
                continue
            }
            guard allowsLinks, units[cursor] == 91, !isEscaped(in: units, at: cursor, start: start),
                  !(cursor > start && units[cursor - 1] == 33),
                  let labelEnd = balancedEnd(in: units, at: cursor, end: end, open: 91, close: 93, skipsCode: true),
                  labelEnd + 1 < end, units[labelEnd + 1] == 40,
                  let destinationEnd = balancedEnd(in: units, at: labelEnd + 1, end: end, open: 40, close: 41) else {
                cursor += 1
                continue
            }
            let rawDestination = String(decoding: units[(labelEnd + 2)..<destinationEnd], as: UTF16.self)
            let labelRange = NSRange(location: cursor + 1, length: labelEnd - cursor - 1)
            if let url = linkURL(from: rawDestination) {
                let syntax = [NSRange(location: cursor, length: 1), NSRange(location: labelEnd, length: destinationEnd - labelEnd + 1)]
                result.append(MarkdownSpan(kind: .link(url), contentRange: labelRange, syntaxRanges: syntax))
            }
            // Label formatting is independent of the surrounding delimiters.
            // This also keeps URL punctuation from becoming inline markup.
            result.append(contentsOf: inlineSpans(in: units, range: labelRange, allowsLinks: false))
            protected.formUnion(cursor...destinationEnd)
            cursor = destinationEnd + 1
        }

        var openers: [Delimiter] = []
        cursor = start
        while cursor < end {
            let character = units[cursor]
            guard [UInt16(42), 95, 126].contains(character), !protected.contains(cursor), !isEscaped(in: units, at: cursor, start: start) else {
                cursor += 1
                continue
            }
            let count = runLength(in: units, at: cursor, end: end, matching: character)
            if character == 126, count < 2 { cursor += count; continue }
            let before = scalar(in: units, before: cursor, start: start)
            let after = scalar(in: units, at: cursor + count, end: end)
            let leftFlanking = !isWhitespace(after) && (!isPunctuation(after) || isWhitespace(before) || isPunctuation(before))
            let rightFlanking = !isWhitespace(before) && (!isPunctuation(before) || isWhitespace(after) || isPunctuation(after))
            let canOpen = leftFlanking && (character != 95 || !rightFlanking || isPunctuation(before))
            let canClose = rightFlanking && (character != 95 || !leftFlanking || isPunctuation(after))
            var remaining = count
            var consumed = 0

            if canClose {
                while remaining > 0 {
                    guard let index = openers.lastIndex(where: { opener in
                        guard opener.character == character, opener.remaining > 0 else { return false }
                        if character == 126 { return opener.remaining >= 2 && remaining >= 2 }
                        let ruleOfThree = (opener.canClose || canOpen) && (opener.remaining + remaining) % 3 == 0
                            && opener.remaining % 3 != 0 && remaining % 3 != 0
                        return !ruleOfThree
                    }) else { break }
                    let length = min(openers[index].remaining, remaining) >= 2 ? 2 : 1
                    let opening = NSRange(location: openers[index].start + openers[index].remaining - length, length: length)
                    let closing = NSRange(location: cursor + consumed, length: length)
                    guard NSMaxRange(opening) < closing.location else { break }
                    let kind: MarkdownSpanKind = character == 126 ? .strikethrough : length == 2 ? .strong : .emphasis
                    result.append(MarkdownSpan(kind: kind,
                        contentRange: NSRange(location: NSMaxRange(opening), length: closing.location - NSMaxRange(opening)),
                        syntaxRanges: [opening, closing]))
                    openers[index].remaining -= length
                    remaining -= length
                    consumed += length
                    if index + 1 < openers.count { openers.removeSubrange((index + 1)..<openers.count) }
                    if openers[index].remaining == 0 { openers.remove(at: index) }
                    if character == 126, remaining < 2 { break }
                }
            }
            if canOpen, remaining > 0 {
                openers.append(Delimiter(character: character, start: cursor + consumed, remaining: remaining, canClose: canClose))
            }
            cursor += count
        }
        return result
    }

    private static func isEscaped(in units: [UInt16], at offset: Int, start: Int) -> Bool {
        var cursor = offset
        while cursor > start, units[cursor - 1] == 92 { cursor -= 1 }
        return (offset - cursor) % 2 != 0
    }

    private static func codeSpanClosing(in units: [UInt16], at start: Int, end: Int) -> Int? {
        let count = runLength(in: units, at: start, end: end, matching: 96)
        var cursor = start + count
        while cursor < end {
            if units[cursor] == 96 {
                let closeCount = runLength(in: units, at: cursor, end: end, matching: 96)
                if closeCount == count { return cursor }
                cursor += closeCount
            } else { cursor += 1 }
        }
        return nil
    }

    private static func balancedEnd(in units: [UInt16], at start: Int, end: Int, open: UInt16, close: UInt16, skipsCode: Bool = false) -> Int? {
        var depth = 1
        var cursor = start + 1
        while cursor < end {
            if units[cursor] == 92 { cursor += 2; continue }
            if skipsCode, units[cursor] == 96,
               let codeEnd = codeSpanClosing(in: units, at: cursor, end: end) {
                cursor = codeEnd + runLength(in: units, at: codeEnd, end: end, matching: 96)
                continue
            }
            if units[cursor] == open { depth += 1 }
            if units[cursor] == close {
                depth -= 1
                if depth == 0 { return cursor }
            }
            cursor += 1
        }
        return nil
    }

    private static func linkURL(from rawDestination: String) -> URL? {
        let trimmed = rawDestination.trimmingCharacters(in: .whitespacesAndNewlines)
        let destination: String
        if trimmed.hasPrefix("<"), let close = trimmed.firstIndex(of: ">") {
            destination = String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
        } else {
            destination = String(trimmed.prefix(while: { !$0.isWhitespace }))
        }
        let unescaped = destination.replacingOccurrences(of: "\\(", with: "(")
            .replacingOccurrences(of: "\\)", with: ")").replacingOccurrences(of: "\\\\", with: "\\")
        guard let url = URL(string: unescaped), let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else { return nil }
        return url
    }

    private static func scalar(in units: [UInt16], at offset: Int, end: Int) -> Unicode.Scalar? {
        guard offset < end else { return nil }
        let first = units[offset]
        if (0xD800...0xDBFF).contains(first), offset + 1 < end,
           (0xDC00...0xDFFF).contains(units[offset + 1]) {
            return Unicode.Scalar(0x10000 + (UInt32(first) - 0xD800) * 0x400 + UInt32(units[offset + 1]) - 0xDC00)
        }
        return Unicode.Scalar(first)
    }

    private static func scalar(in units: [UInt16], before offset: Int, start: Int) -> Unicode.Scalar? {
        guard offset > start else { return nil }
        if (0xDC00...0xDFFF).contains(units[offset - 1]), offset - 2 >= start,
           (0xD800...0xDBFF).contains(units[offset - 2]) {
            return scalar(in: units, at: offset - 2, end: offset)
        }
        return Unicode.Scalar(units[offset - 1])
    }

    private static func isWhitespace(_ scalar: Unicode.Scalar?) -> Bool {
        guard let scalar else { return true }
        return CharacterSet.whitespacesAndNewlines.contains(scalar)
    }

    private static func isPunctuation(_ scalar: Unicode.Scalar?) -> Bool {
        guard let scalar else { return false }
        return CharacterSet.punctuationCharacters.contains(scalar) || CharacterSet.symbols.contains(scalar)
    }
}
