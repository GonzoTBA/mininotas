import AppKit

@MainActor
enum NotePrintService {
    static func print(note: OpenNote) {
        let operation = NSPrintOperation(view: printableView(for: note), printInfo: printInfo())
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        operation.run()
    }

    static func exportPDF(note: OpenNote) {
        let panel = NSSavePanel()
        panel.title = L10n.text("export_pdf")
        panel.nameFieldStringValue = defaultPDFName(for: note.note.title)
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let view = printableView(for: note)
        let data = NSMutableData()
        let operation = NSPrintOperation.pdfOperation(
            with: view,
            inside: view.bounds,
            to: data,
            printInfo: printInfo()
        )
        operation.showsPrintPanel = false
        operation.showsProgressPanel = true
        guard operation.run() else { return }
        do {
            try data.write(to: url)
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }

    nonisolated static func defaultPDFName(for title: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:")
        let safeTitle = title.components(separatedBy: forbidden).joined(separator: "-")
        return (safeTitle.isEmpty ? "MiniNotas" : safeTitle) + ".pdf"
    }

    private static func printInfo() -> NSPrintInfo {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.topMargin = 54
        info.bottomMargin = 54
        info.leftMargin = 58
        info.rightMargin = 58
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        return info
    }

    private static func printableView(for note: OpenNote) -> NSTextView {
        let info = printInfo()
        let width = max(420, info.paperSize.width - info.leftMargin - info.rightMargin)
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 1))
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 20, height: 18)
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: width - 40, height: .greatestFiniteMagnitude)
        textView.textStorage?.setAttributedString(PrintableMarkdown.attributedNote(title: note.note.title, source: note.content))
        textView.layoutManager?.ensureLayout(for: textView.textContainer!)
        let usedHeight = textView.layoutManager?.usedRect(for: textView.textContainer!).height ?? 0
        textView.frame.size.height = max(info.paperSize.height - info.topMargin - info.bottomMargin, ceil(usedHeight) + 36)
        return textView
    }
}

enum PrintableMarkdown {
    static func attributedNote(title: String, source: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let document = MarkdownDocument(source)
        let titleFont = NSFont.boldSystemFont(ofSize: 25)
        append(title, font: titleFont, spacingAfter: 16, to: result)

        var blocks = document.blocks
        if case let .heading(level, text) = blocks.first?.kind,
           level == 1,
           text.localizedCaseInsensitiveCompare(title) == .orderedSame {
            blocks.removeFirst()
        }

        for block in blocks {
            switch block.kind {
            case let .heading(level, text):
                let scale: CGFloat = [22, 19, 17, 15, 14, 14][min(max(level, 1), 6) - 1]
                append(inline(text), font: NSFont.boldSystemFont(ofSize: scale), spacingBefore: 8, spacingAfter: 7, to: result)
            case let .paragraph(text):
                append(inline(text), font: NSFont.systemFont(ofSize: 13), spacingAfter: 9, to: result)
            case let .unorderedList(items):
                for item in items {
                    let indentation = String(repeating: "    ", count: item.depth)
                    append(indentation + printableBullet(for: item.text) + inline(listText(item.text)), font: NSFont.systemFont(ofSize: 13), spacingAfter: 3, to: result)
                }
                append("", font: NSFont.systemFont(ofSize: 4), spacingAfter: 4, to: result)
            case let .orderedList(items):
                for (index, item) in items.enumerated() {
                    let indentation = String(repeating: "    ", count: item.depth)
                    append(indentation + "\(index + 1). " + inline(item.text), font: NSFont.systemFont(ofSize: 13), spacingAfter: 3, to: result)
                }
                append("", font: NSFont.systemFont(ofSize: 4), spacingAfter: 4, to: result)
            case let .quote(text):
                append("❘ " + inline(text), font: NSFontManager.shared.convert(NSFont.systemFont(ofSize: 13), toHaveTrait: .italicFontMask), color: .secondaryLabelColor, spacingAfter: 9, to: result)
            case let .code(text):
                append(text, font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular), color: .labelColor, spacingAfter: 10, to: result)
            case .divider:
                append("────────────────────────────────────────", font: NSFont.systemFont(ofSize: 10), color: .separatorColor, spacingAfter: 10, to: result)
            }
        }
        return result
    }

    private static func append(
        _ text: String,
        font: NSFont,
        color: NSColor = .labelColor,
        spacingBefore: CGFloat = 0,
        spacingAfter: CGFloat = 0,
        to result: NSMutableAttributedString
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.paragraphSpacingBefore = spacingBefore
        paragraph.paragraphSpacing = spacingAfter
        paragraph.lineSpacing = 3
        result.append(NSAttributedString(string: text + "\n", attributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]))
    }

    private static func printableBullet(for text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("[x]") || trimmed.hasPrefix("[X]") { return "☑ " }
        if trimmed.hasPrefix("[ ]") { return "☐ " }
        return "• "
    }

    private static func listText(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("[ ]") || trimmed.hasPrefix("[x]") || trimmed.hasPrefix("[X]") {
            return String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    private static func inline(_ text: String) -> String {
        var result = text
        if let regex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\((https?://[^\s)]+)\)"#) {
            result = regex.stringByReplacingMatches(in: result, range: NSRange(location: 0, length: (result as NSString).length), withTemplate: "$1 ($2)")
        }
        result = result.replacingOccurrences(of: "**", with: "")
        result = result.replacingOccurrences(of: "__", with: "")
        result = result.replacingOccurrences(of: "`", with: "")
        return result
    }
}
