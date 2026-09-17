import Foundation

struct VaultNote: Identifiable, Hashable, Codable {
    let path: String
    let relativePath: String

    var id: String { path }

    var isEncrypted: Bool {
        URL(fileURLWithPath: path).pathExtension.lowercased() == "mdenc"
    }

    var title: String {
        let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        return GermanDate.displayTitle(for: name)
    }
}

struct NoteSearchResult: Identifiable, Hashable {
    let note: VaultNote
    let snippet: String?

    var id: String { note.id }
}

enum MarkdownSyntax {
    static func isDivider(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed == "---" || trimmed == "***" || trimmed == "___"
    }
}

enum MarkdownLinkSyntax {
    static func destination(in markdown: String) -> URL? {
        guard let regex = try? NSRegularExpression(pattern: #"^\[[^\]]+\]\((https?://[^\s)]+)\)$"#),
              let match = regex.firstMatch(in: markdown, range: NSRange(location: 0, length: (markdown as NSString).length)) else { return nil }
        return URL(string: (markdown as NSString).substring(with: match.range(at: 1)))
    }
}

enum NoteSearchMatching {
    static func matches(query: String, in value: String, locale: Locale = .current) -> Bool {
        let normalizedQuery = query.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: locale)
        let normalizedValue = value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: locale)
        let terms = normalizedQuery.split(whereSeparator: { $0.isWhitespace })
        return !terms.isEmpty && terms.allSatisfy { normalizedValue.contains($0) }
    }
}

enum InternalLinkEditing {
    static func link(to title: String) -> String {
        "[[\(title)]]"
    }

    static func insertingLink(to title: String, in text: String, replacing range: NSRange) -> String? {
        let source = text as NSString
        guard range.location >= 0, NSMaxRange(range) <= source.length else { return nil }
        return source.replacingCharacters(in: range, with: link(to: title))
    }

    static func destination(in markdown: String) -> String? {
        guard markdown.hasPrefix("[["), markdown.hasSuffix("]]"), markdown.count > 4 else { return nil }
        let body = String(markdown.dropFirst(2).dropLast(2))
        return body.split(separator: "|", maxSplits: 1).first.map(String.init)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func url(for title: String) -> URL? {
        var components = URLComponents()
        components.scheme = "mininotas"
        components.host = "note"
        components.queryItems = [URLQueryItem(name: "title", value: title)]
        return components.url
    }

    static func destination(from link: Any) -> String? {
        let url: URL?
        if let value = link as? URL { url = value }
        else if let value = link as? String { url = URL(string: value) }
        else { url = nil }
        guard let url, url.scheme == "mininotas", url.host == "note" else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "title" })?.value
    }
}

enum ClipboardEditing {
    static func selectedPlainText(in source: String, range: NSRange) -> String? {
        guard range.length > 0,
              NSMaxRange(range) <= (source as NSString).length else { return nil }
        return (source as NSString).substring(with: range)
    }
}

enum CalendarDayTracking {
    static func shouldAdvanceSelectedDate(
        selectedDate: Date,
        observedDay: Date,
        currentDate: Date,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Bool {
        !calendar.isDate(observedDay, inSameDayAs: currentDate)
            && calendar.isDate(selectedDate, inSameDayAs: observedDay)
    }
}

struct OpenNote: Identifiable, Hashable {
    var note: VaultNote
    var content: String
    var savedContent: String

    var id: String { note.id }
    var isDirty: Bool { content != savedContent }
}

enum EditorMode: String {
    case reading
    case normal
    case insert
}

enum VimEditing {
    static func lineRange(in text: String, cursor: Int) -> NSRange {
        let value = text as NSString
        let safeCursor = min(max(0, cursor), value.length)
        return value.lineRange(for: NSRange(location: safeCursor, length: 0))
    }

    static func lineRange(in text: String, cursor: Int, count: Int) -> NSRange {
        let value = text as NSString
        let first = lineRange(in: text, cursor: cursor)
        var end = NSMaxRange(first)
        for _ in 1..<max(1, count) {
            guard end < value.length else { break }
            end = NSMaxRange(value.lineRange(for: NSRange(location: end, length: 0)))
        }
        return NSRange(location: first.location, length: end - first.location)
    }

    static func replacementRange(in text: String, cursor: Int, count: Int) -> NSRange? {
        let source = text as NSString
        guard cursor >= 0, cursor < source.length else { return nil }
        let line = source.lineRange(for: NSRange(location: cursor, length: 0))
        var available = NSMaxRange(line) - cursor
        if available > 0, NSMaxRange(line) <= source.length,
           source.substring(with: NSRange(location: NSMaxRange(line) - 1, length: 1)) == "\n" {
            available -= 1
        }
        let length = min(max(1, count), available)
        return length > 0 ? NSRange(location: cursor, length: length) : nil
    }

    static func appendPosition(in text: String, cursor: Int) -> Int {
        let source = text as NSString
        guard source.length > 0 else { return 0 }
        let safeCursor = min(max(0, cursor), source.length)
        guard safeCursor < source.length else { return source.length }
        let lineRange = source.lineRange(for: NSRange(location: safeCursor, length: 0))
        var lineContentEnd = NSMaxRange(lineRange)
        if lineContentEnd > lineRange.location,
           source.substring(with: NSRange(location: lineContentEnd - 1, length: 1)) == "\n" {
            lineContentEnd -= 1
        }
        return min(safeCursor + 1, lineContentEnd)
    }

    static func changeWordRange(in text: String, cursor: Int, count: Int = 1) -> NSRange? {
        let source = text as NSString
        guard cursor >= 0, cursor < source.length else { return nil }

        func isWordCharacter(at location: Int) -> Bool {
            let scalar = source.substring(with: NSRange(location: location, length: 1)).unicodeScalars.first
            return scalar.map { CharacterSet.alphanumerics.contains($0) || $0 == "_" } ?? false
        }

        var end = cursor
        for wordIndex in 0..<max(1, count) {
            if wordIndex > 0 {
                while end < source.length, !isWordCharacter(at: end),
                      source.substring(with: NSRange(location: end, length: 1)) != "\n" {
                    end += 1
                }
            }
            while end < source.length, isWordCharacter(at: end) { end += 1 }
        }
        return end > cursor ? NSRange(location: cursor, length: end - cursor) : nil
    }
}

enum CopyEditing {
    static func hasCopyableSelection(_ range: NSRange) -> Bool {
        range.length > 0
    }
}

enum MarkdownListEditing {
    static func checklistPrefix(in line: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"^(\s*[-*+]\s+\[[ xX]\]\s*)"#),
              let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) else { return nil }
        return (line as NSString).substring(with: match.range(at: 1))
    }

    static func isChecklistCompleted(_ line: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: #"^\s*[-*+]\s+\[([ xX])\]"#),
              let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) else { return false }
        return (line as NSString).substring(with: match.range(at: 1)).lowercased() == "x"
    }

    static func bulletPrefix(in line: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"^(\s*[-*+] )"#),
              let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) else { return nil }
        return (line as NSString).substring(with: match.range(at: 1))
    }

    static func orderedPrefix(in line: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"^(\s*)((?:\d+\.)+)\s+"#),
              let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) else { return nil }
        return (line as NSString).substring(with: match.range)
    }

    static func orderedComponents(in line: String) -> (indentation: String, numbers: [Int])? {
        guard let regex = try? NSRegularExpression(pattern: #"^(\s*)((?:\d+\.)+)\s+"#),
              let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) else { return nil }
        let source = line as NSString
        let indentation = source.substring(with: match.range(at: 1))
        let marker = source.substring(with: match.range(at: 2))
        let numbers = marker.split(separator: ".").compactMap { Int($0) }
        return numbers.isEmpty ? nil : (indentation, numbers)
    }

    static func orderedPrefix(indentation: String, numbers: [Int]) -> String {
        indentation + numbers.map(String.init).joined(separator: ".") + ". "
    }

    static func continuationPrefix(in line: String) -> String? {
        if let prefix = checklistPrefix(in: line) {
            let indentation = String(prefix.prefix(while: { $0 == " " || $0 == "\t" }))
            return indentation + "- [ ] "
        }
        if let prefix = bulletPrefix(in: line) { return prefix }
        guard let ordered = orderedComponents(in: line) else { return nil }
        var numbers = ordered.numbers
        numbers[numbers.count - 1] += 1
        return orderedPrefix(indentation: ordered.indentation, numbers: numbers)
    }

    static func listPrefix(in line: String) -> String? {
        checklistPrefix(in: line) ?? bulletPrefix(in: line) ?? orderedPrefix(in: line)
    }

    static func isEmptyBullet(_ line: String) -> Bool {
        guard let prefix = bulletPrefix(in: line) else { return false }
        return line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces).isEmpty
    }

    static func isEmptyListItem(_ line: String) -> Bool {
        if let prefix = checklistPrefix(in: line) {
            return line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces).isEmpty
        }
        guard let prefix = listPrefix(in: line) else { return false }
        return line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces).isEmpty
    }

    static func checklistLine(from line: String) -> String {
        if checklistPrefix(in: line) != nil { return line }

        let indentation = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
        if let prefix = bulletPrefix(in: line) {
            return indentation + "- [ ] " + line.dropFirst(prefix.count)
        }
        if let prefix = orderedPrefix(in: line) {
            return indentation + "- [ ] " + line.dropFirst(prefix.count)
        }
        return indentation + "- [ ] " + line.dropFirst(indentation.count)
    }

    static func checklistStateRange(in text: String, cursor: Int) -> NSRange? {
        let source = text as NSString
        guard source.length > 0 else { return nil }
        let safeCursor = min(max(0, cursor), source.length - 1)
        let lineRange = source.lineRange(for: NSRange(location: safeCursor, length: 0))
        let line = source.substring(with: lineRange).trimmingCharacters(in: .newlines)
        guard let match = try? NSRegularExpression(pattern: #"^\s*[-*+]\s+\[([ xX])\]"#)
            .firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) else { return nil }
        return NSRange(location: lineRange.location + match.range(at: 1).location, length: 1)
    }

    static func toggledChecklist(in text: String, cursor: Int) -> String? {
        guard let stateRange = checklistStateRange(in: text, cursor: cursor) else { return nil }
        let source = text as NSString
        let state = source.substring(with: stateRange)
        return source.replacingCharacters(in: stateRange, with: state.lowercased() == "x" ? " " : "x")
    }

    static func nestedOrderedPrefix(in line: String) -> String? {
        guard let ordered = orderedComponents(in: line) else { return nil }
        return orderedPrefix(indentation: ordered.indentation + "  ", numbers: ordered.numbers + [1])
    }

    static func outdentedOrderedPrefix(in line: String) -> String? {
        guard let ordered = orderedComponents(in: line) else { return nil }
        let indentation = String(ordered.indentation.dropFirst(min(2, ordered.indentation.count)))
        let numbers = ordered.numbers.count > 1 ? Array(ordered.numbers.dropLast()) : ordered.numbers
        return orderedPrefix(indentation: indentation, numbers: numbers)
    }

    static func itemRange(in text: String, cursor: Int) -> NSRange? {
        let source = text as NSString
        guard source.length > 0 else { return nil }
        let safeCursor = min(max(0, cursor), source.length - 1)
        let firstLine = source.lineRange(for: NSRange(location: safeCursor, length: 0))
        let firstText = source.substring(with: firstLine).trimmingCharacters(in: .newlines)
        guard let firstPrefix = listPrefix(in: firstText) else { return nil }
        let indentation = String(firstPrefix.prefix(while: { $0 == " " || $0 == "\t" }))
        var end = NSMaxRange(firstLine)

        while end < source.length {
            let nextLine = source.lineRange(for: NSRange(location: end, length: 0))
            let nextText = source.substring(with: nextLine).trimmingCharacters(in: .newlines)
            if let nextPrefix = listPrefix(in: nextText) {
                let nextIndentation = String(nextPrefix.prefix(while: { $0 == " " || $0 == "\t" }))
                if nextIndentation.count <= indentation.count { break }
            } else if !nextText.trimmingCharacters(in: .whitespaces).isEmpty {
                let nextIndentation = String(nextText.prefix(while: { $0 == " " || $0 == "\t" }))
                if nextIndentation.count <= indentation.count { break }
            }
            end = NSMaxRange(nextLine)
        }
        return NSRange(location: firstLine.location, length: end - firstLine.location)
    }

    static func canReorderItem(in text: String, sourceRange: NSRange, before targetRange: NSRange) -> Bool {
        guard NSIntersectionRange(sourceRange, targetRange).length == 0 else { return false }
        let source = text as NSString
        let sourceLine = source.substring(with: source.lineRange(for: NSRange(location: sourceRange.location, length: 0))).trimmingCharacters(in: .newlines)
        let targetLine = source.substring(with: source.lineRange(for: NSRange(location: targetRange.location, length: 0))).trimmingCharacters(in: .newlines)
        guard let sourcePrefix = listPrefix(in: sourceLine), let targetPrefix = listPrefix(in: targetLine) else { return false }
        let sourceIndentation = String(sourcePrefix.prefix(while: { $0 == " " || $0 == "\t" }))
        let targetIndentation = String(targetPrefix.prefix(while: { $0 == " " || $0 == "\t" }))
        return sourceIndentation == targetIndentation
    }

    static func previousSiblingItemRange(in text: String, sourceRange: NSRange, before cursor: Int) -> NSRange? {
        let source = text as NSString
        guard source.length > 0 else { return nil }
        var candidate: NSRange?
        var location = 0
        while location < source.length {
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            if lineRange.location < cursor,
               let itemRange = itemRange(in: text, cursor: lineRange.location),
               canReorderItem(in: text, sourceRange: sourceRange, before: itemRange) {
                candidate = itemRange
            }
            location = NSMaxRange(lineRange)
        }
        return candidate
    }

    static func reorderedText(in text: String, sourceRange: NSRange, targetRange: NSRange, placeAfterTarget: Bool) -> String? {
        guard canReorderItem(in: text, sourceRange: sourceRange, before: targetRange) else { return nil }
        let source = text as NSString
        let movedItem = source.substring(with: sourceRange)
        var result = text
        result = (result as NSString).replacingCharacters(in: sourceRange, with: "")

        var adjustedTargetLocation = targetRange.location
        if sourceRange.location < targetRange.location { adjustedTargetLocation -= sourceRange.length }
        let insertionLocation = placeAfterTarget ? adjustedTargetLocation + targetRange.length : adjustedTargetLocation
        result = (result as NSString).replacingCharacters(in: NSRange(location: insertionLocation, length: 0), with: movedItem)
        return result
    }
}

enum NoteNaming {
    static func availableURL(in vault: URL, baseName: String, fileManager: FileManager = .default) -> URL {
        var suffix = 1
        var candidate = vault.appendingPathComponent("\(baseName).md")
        while fileManager.fileExists(atPath: candidate.path) {
            suffix += 1
            candidate = vault.appendingPathComponent("\(baseName) \(suffix).md")
        }
        return candidate
    }
}

enum GermanDate {
    static let storageFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static let displayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "dd.MM.yyyy"
        return formatter
    }()

    static func filename(for date: Date) -> String {
        storageFormatter.string(from: date) + ".md"
    }

    static func display(_ date: Date) -> String {
        displayFormatter.string(from: date)
    }

    static func displayTitle(for filenameStem: String) -> String {
        guard let date = storageFormatter.date(from: filenameStem) else { return filenameStem }
        return display(date)
    }
}
