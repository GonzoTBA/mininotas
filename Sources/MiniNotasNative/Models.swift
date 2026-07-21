import Foundation

struct VaultNote: Identifiable, Hashable, Codable {
    let path: String
    let relativePath: String

    var id: String { path }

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

enum ClipboardEditing {
    static func selectedPlainText(in source: String, range: NSRange) -> String? {
        guard range.length > 0,
              NSMaxRange(range) <= (source as NSString).length else { return nil }
        return (source as NSString).substring(with: range)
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

    static func isEmptyBullet(_ line: String) -> Bool {
        guard let prefix = bulletPrefix(in: line) else { return false }
        return line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces).isEmpty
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
