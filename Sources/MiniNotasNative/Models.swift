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
}

enum CopyEditing {
    static func hasCopyableSelection(_ range: NSRange) -> Bool {
        range.length > 0
    }
}

enum MarkdownListEditing {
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
        if let prefix = bulletPrefix(in: line) { return prefix }
        guard let ordered = orderedComponents(in: line) else { return nil }
        var numbers = ordered.numbers
        numbers[numbers.count - 1] += 1
        return orderedPrefix(indentation: ordered.indentation, numbers: numbers)
    }

    static func listPrefix(in line: String) -> String? {
        bulletPrefix(in: line) ?? orderedPrefix(in: line)
    }

    static func isEmptyBullet(_ line: String) -> Bool {
        guard let prefix = bulletPrefix(in: line) else { return false }
        return line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces).isEmpty
    }

    static func isEmptyListItem(_ line: String) -> Bool {
        guard let prefix = listPrefix(in: line) else { return false }
        return line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces).isEmpty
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
