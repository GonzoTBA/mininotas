import SwiftUI

struct MarkdownDocument {
    struct Block: Identifiable {
        enum Kind {
            case heading(level: Int, text: String)
            case paragraph(String)
            case unorderedList([ListItem])
            case orderedList([ListItem])
            case quote(String)
            case code(String)
            case divider
        }

        let id: Int
        let kind: Kind
    }

    struct ListItem {
        let depth: Int
        let text: String
    }

    let blocks: [Block]

    init(_ source: String) {
        var result: [Block] = []
        var paragraph: [String] = []
        var lines = source.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
        var index = 0

        func append(_ kind: Block.Kind) {
            result.append(Block(id: result.count, kind: kind))
        }

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            append(.paragraph(paragraph.joined(separator: "\n")))
            paragraph.removeAll()
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                flushParagraph()
                index += 1
                var code: [String] = []
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[index])
                    index += 1
                }
                append(.code(code.joined(separator: "\n")))
            } else if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                append(.divider)
            } else if let heading = Self.heading(from: line) {
                flushParagraph()
                append(.heading(level: heading.level, text: heading.text))
            } else if Self.unorderedItem(from: line) != nil {
                flushParagraph()
                var items: [ListItem] = []
                while index < lines.count, let item = Self.unorderedItem(from: lines[index]) {
                    items.append(item)
                    index += 1
                }
                index -= 1
                append(.unorderedList(items))
            } else if Self.orderedItem(from: line) != nil {
                flushParagraph()
                var items: [ListItem] = []
                while index < lines.count, let item = Self.orderedItem(from: lines[index]) {
                    items.append(item)
                    index += 1
                }
                index -= 1
                append(.orderedList(items))
            } else if trimmed.hasPrefix(">") {
                flushParagraph()
                var quotes: [String] = []
                while index < lines.count {
                    let quoteLine = lines[index].trimmingCharacters(in: .whitespaces)
                    guard quoteLine.hasPrefix(">") else { break }
                    quotes.append(quoteLine.dropFirst().trimmingCharacters(in: .whitespaces))
                    index += 1
                }
                index -= 1
                append(.quote(quotes.joined(separator: "\n")))
            } else if trimmed.isEmpty {
                flushParagraph()
            } else {
                paragraph.append(line)
            }
            index += 1
        }
        flushParagraph()
        blocks = result
        lines.removeAll()
    }

    private static func heading(from line: String) -> (level: Int, text: String)? {
        let hashes = line.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(hashes), line.dropFirst(hashes).first == " " else { return nil }
        return (hashes, String(line.dropFirst(hashes + 1)))
    }

    private static func unorderedItem(from line: String) -> ListItem? {
        let leading = line.prefix(while: { $0 == " " || $0 == "\t" })
        let remainder = line.dropFirst(leading.count)
        guard remainder.count >= 2,
              ["-", "*", "+"].contains(String(remainder.first!)),
              remainder.dropFirst().first == " " else { return nil }
        return ListItem(depth: indentationDepth(leading), text: String(remainder.dropFirst(2)))
    }

    private static func orderedItem(from line: String) -> ListItem? {
        let leading = line.prefix(while: { $0 == " " || $0 == "\t" })
        let remainder = line.dropFirst(leading.count)
        guard let dot = remainder.firstIndex(of: "."),
              !remainder[..<dot].isEmpty,
              remainder[..<dot].allSatisfy(\.isNumber),
              remainder.index(after: dot) < remainder.endIndex,
              remainder[remainder.index(after: dot)] == " " else { return nil }
        let textStart = remainder.index(dot, offsetBy: 2)
        return ListItem(depth: indentationDepth(leading), text: String(remainder[textStart...]))
    }

    private static func indentationDepth(_ whitespace: Substring) -> Int {
        let width = whitespace.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) }
        return width / 2
    }
}

struct MarkdownReader: View {
    let title: String
    let source: String
    let fontSize: Double
    let lineSpacing: Double

    private var document: MarkdownDocument { MarkdownDocument(source) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8 + lineSpacing) {
                Text(title)
                    .font(.system(size: fontSize * 1.8, weight: .bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(.bottom, 8)
                ForEach(document.blocks) { block in
                    blockView(block.kind)
                }
            }
            .padding(.horizontal, 48)
            .padding(.vertical, 32)
            .frame(maxWidth: 850, alignment: .leading)
        }
    }

    @ViewBuilder
    private func blockView(_ kind: MarkdownDocument.Block.Kind) -> some View {
        switch kind {
        case let .heading(level, text):
            Text(inline(text))
                .font(headingFont(level))
                .lineSpacing(lineSpacing)
                .fontWeight(level <= 2 ? .bold : .semibold)
                .padding(.top, level == 1 ? 8 : 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        case let .paragraph(text):
            Text(inline(text))
                .font(.system(size: fontSize))
                .lineSpacing(lineSpacing)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        case let .unorderedList(items):
            list(items, ordered: false)
        case let .orderedList(items):
            list(items, ordered: true)
        case let .quote(text):
            HStack(spacing: 12) {
                Rectangle().fill(Color.accentColor).frame(width: 3)
                Text(inline(text)).foregroundStyle(.secondary).italic()
                    .font(.system(size: fontSize))
                    .lineSpacing(lineSpacing)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 4)
        case let .code(text):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text).font(.system(size: fontSize, design: .monospaced)).lineSpacing(lineSpacing).textSelection(.enabled)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .textBackgroundColor).opacity(0.65))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        case .divider:
            Divider().padding(.vertical, 10)
        }
    }

    private func list(_ items: [MarkdownDocument.ListItem], ordered: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3 + lineSpacing) {
            ForEach(items.indices, id: \.self) { index in
                let item = items[index]
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(ordered ? "\(index + 1)." : "•")
                        .foregroundStyle(.secondary).frame(width: 22, alignment: .trailing)
                    Text(inline(item.text)).font(.system(size: fontSize)).lineSpacing(lineSpacing).textSelection(.enabled)
                }
                .padding(.leading, CGFloat(item.depth * 18))
            }
        }
    }

    private func inline(_ source: String) -> AttributedString {
        (try? AttributedString(markdown: source, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(source)
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .system(size: fontSize * 1.8)
        case 2: .system(size: fontSize * 1.5)
        case 3: .system(size: fontSize * 1.3)
        case 4: .system(size: fontSize * 1.15)
        default: .system(size: fontSize, weight: .semibold)
        }
    }
}
