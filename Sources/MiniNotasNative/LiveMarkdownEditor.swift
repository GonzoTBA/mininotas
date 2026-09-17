import AppKit
import SwiftUI

struct LiveMarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    let fontSize: Double
    let lineSpacing: Double
    let mode: EditorMode
    let autofocus: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = EdgeScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false

        let textView = ModalTextView(frame: .zero)
        textView.editorMode = mode
        textView.isRichText = false
        textView.isEditable = true
        textView.isSelectable = true
        textView.isAutomaticLinkDetectionEnabled = true
        // Markdown delimiters must remain literal source text. In particular, macOS
        // otherwise turns "---" into an em dash shortly after it is typed.
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 0, height: 4)
        textView.textContainer?.widthTracksTextView = true
        textView.autoresizingMask = [.width]
        textView.delegate = context.coordinator
        textView.registerForDraggedTypes([.miniNotasListItem])
        textView.string = text
        scrollView.documentView = textView
        scrollView.editor = textView
        context.coordinator.textView = textView
        context.coordinator.restyle()

        if autofocus {
            DispatchQueue.main.async { textView.window?.makeFirstResponder(textView) }
        }
        return scrollView
    }

    final class EdgeScrollView: NSScrollView {
        weak var editor: NSTextView?

        override func layout() {
            super.layout()
            guard let editor else { return }
            let readableWidth: CGFloat = 754
            editor.textContainerInset.width = max(48, (contentSize.width - readableWidth) / 2)
        }
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        (textView as? ModalTextView)?.editorMode = mode
        if textView.string != text {
            let selection = textView.selectedRange()
            context.coordinator.isStyling = true
            textView.string = text
            textView.setSelectedRange(NSRange(location: min(selection.location, (text as NSString).length), length: 0))
            context.coordinator.isStyling = false
        }
        context.coordinator.restyle()
    }

    final class ModalTextView: NSTextView {
        var editorMode: EditorMode = .normal { didSet { needsDisplay = true } }
        private var dragSourceRange: NSRange?
        private var hasStartedDragging = false
        private var dropTargetRange: NSRange? { didSet { needsDisplay = true } }
        private var dropAfterTarget = false { didSet { needsDisplay = true } }
        private var checklistTrackingArea: NSTrackingArea?
        private var checklistCursorIsActive = false

        deinit {
            if checklistCursorIsActive { NSCursor.pop() }
        }

        override func insertNewline(_ sender: Any?) {
            guard editorMode == .insert else { super.insertNewline(sender); return }
            let source = string as NSString
            let cursor = selectedRange().location
            let lineRange = source.lineRange(for: NSRange(location: min(cursor, source.length), length: 0))
            let line = source.substring(with: lineRange).trimmingCharacters(in: .newlines)
            guard let prefix = MarkdownListEditing.listPrefix(in: line) else {
                super.insertNewline(sender)
                return
            }
            if MarkdownListEditing.isEmptyListItem(line) {
                let prefixRange = NSRange(location: lineRange.location, length: (prefix as NSString).length)
                insertText("", replacementRange: prefixRange)
            } else {
                super.insertNewline(sender)
                insertText(MarkdownListEditing.continuationPrefix(in: line) ?? prefix, replacementRange: selectedRange())
            }
        }

        func insertChecklist() {
            let source = string as NSString
            let selection = selectedRange()
            guard source.length > 0 else {
                insertText("- [ ] ", replacementRange: selection)
                setSelectedRange(NSRange(location: 6, length: 0))
                return
            }
            let safeLocation = min(selection.location, source.length)
            let lineRange: NSRange
            if safeLocation == source.length,
               source.substring(with: NSRange(location: source.length - 1, length: 1)) == "\n" {
                lineRange = NSRange(location: source.length, length: 0)
            } else {
                lineRange = source.lineRange(for: NSRange(location: min(safeLocation, source.length - 1), length: 0))
            }
            var contentRange = lineRange
            if contentRange.length > 0,
               source.substring(with: NSRange(location: NSMaxRange(contentRange) - 1, length: 1)) == "\n" {
                contentRange.length -= 1
            }
            let line = source.substring(with: contentRange)
            let replacement = MarkdownListEditing.checklistLine(from: line)
            guard replacement != line else { return }

            let originalPrefixLength = MarkdownListEditing.listPrefix(in: line)?.count
                ?? String(line.prefix(while: { $0 == " " || $0 == "\t" })).count
            let newPrefixLength = MarkdownListEditing.checklistPrefix(in: replacement)?.count ?? 0
            let relativeSelection = max(0, selection.location - contentRange.location)
            insertText(replacement, replacementRange: contentRange)

            let newLocation: Int
            if relativeSelection <= originalPrefixLength {
                newLocation = contentRange.location + newPrefixLength
            } else {
                newLocation = contentRange.location + relativeSelection + newPrefixLength - originalPrefixLength
            }
            setSelectedRange(NSRange(location: min(newLocation, (string as NSString).length), length: 0))
        }

        override func clicked(onLink link: Any, at charIndex: Int) {
            if let title = InternalLinkEditing.destination(from: link) {
                NotificationCenter.default.post(name: .openInternalLink, object: title)
                return
            }
            super.clicked(onLink: link, at: charIndex)
        }

        override func mouseDown(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            if let stateRange = checklistStateRange(at: point) {
                toggleChecklist(at: stateRange)
                return
            }
            guard let location = characterLocation(for: event),
                  let sourceRange = MarkdownListEditing.itemRange(in: string, cursor: location),
                  isOverListMarker(location, in: sourceRange) else {
                super.mouseDown(with: event)
                return
            }
            dragSourceRange = sourceRange
            hasStartedDragging = false
            window?.trackEvents(
                matching: [.leftMouseDragged, .leftMouseUp],
                timeout: .greatestFiniteMagnitude,
                mode: .eventTracking
            ) { [weak self] trackedEvent, stop in
                guard let self, let trackedEvent else {
                    stop.pointee = true
                    return
                }
                switch trackedEvent.type {
                case .leftMouseDragged:
                    self.beginListItemDrag(with: trackedEvent)
                    stop.pointee = true
                case .leftMouseUp:
                    if let dragSourceRange = self.dragSourceRange {
                        self.setSelectedRange(NSRange(location: dragSourceRange.location, length: 0))
                    }
                    self.dragSourceRange = nil
                    stop.pointee = true
                default:
                    break
                }
            }
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let checklistTrackingArea { removeTrackingArea(checklistTrackingArea) }
            let options: NSTrackingArea.Options = [.mouseMoved, .cursorUpdate, .activeInKeyWindow, .inVisibleRect]
            let area = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
            addTrackingArea(area)
            checklistTrackingArea = area
        }

        override func cursorUpdate(with event: NSEvent) {
            super.cursorUpdate(with: event)
            let point = convert(event.locationInWindow, from: nil)
            updateChecklistCursor(at: point)
        }

        override func mouseMoved(with event: NSEvent) {
            super.mouseMoved(with: event)
            let point = convert(event.locationInWindow, from: nil)
            updateChecklistCursor(at: point)
        }

        private func updateChecklistCursor(at point: NSPoint) {
            let isOverChecklist = checklistStateRange(at: point) != nil
            guard isOverChecklist != checklistCursorIsActive else {
                if isOverChecklist { NSCursor.arrow.set() }
                return
            }
            checklistCursorIsActive = isOverChecklist
            if isOverChecklist { NSCursor.arrow.push() }
            else { NSCursor.pop() }
        }

        override func mouseDragged(with event: NSEvent) {
            guard dragSourceRange != nil else {
                super.mouseDragged(with: event)
                return
            }
            beginListItemDrag(with: event)
        }

        private func beginListItemDrag(with event: NSEvent) {
            guard let dragSourceRange, !hasStartedDragging else { return }
            hasStartedDragging = true

            let pasteboardItem = NSPasteboardItem()
            pasteboardItem.setString("\(dragSourceRange.location):\(dragSourceRange.length)", forType: .miniNotasListItem)
            let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
            let image = dragPreviewImage(for: dragSourceRange)
            let origin = convert(event.locationInWindow, from: nil)
            draggingItem.setDraggingFrame(NSRect(origin: origin, size: image.size), contents: image)
            let session = beginDraggingSession(with: [draggingItem], event: event, source: self)
            session.draggingFormation = .none
            self.dragSourceRange = nil
        }

        override func mouseUp(with event: NSEvent) {
            guard let dragSourceRange, !hasStartedDragging else {
                super.mouseUp(with: event)
                return
            }
            setSelectedRange(NSRange(location: dragSourceRange.location, length: 0))
            self.dragSourceRange = nil
        }

        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
            guard sender.draggingPasteboard.string(forType: .miniNotasListItem) != nil else { return [] }
            return .move
        }

        override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
            guard let destination = dropDestination(for: sender) else {
                clearDropFeedback()
                return []
            }
            dropTargetRange = destination.range
            dropAfterTarget = destination.placeAfter
            return .move
        }

        override func draggingExited(_ sender: NSDraggingInfo?) {
            clearDropFeedback()
        }

        override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
            sender.draggingPasteboard.string(forType: .miniNotasListItem) != nil
        }

        override func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            .move
        }

        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
            defer { clearDropFeedback() }
            guard let rawRange = sender.draggingPasteboard.string(forType: .miniNotasListItem),
                  let sourceRange = Self.range(from: rawRange),
                  let destination = dropDestination(for: sender) else { return false }

            guard let reordered = MarkdownListEditing.reorderedText(
                in: string,
                sourceRange: sourceRange,
                targetRange: destination.range,
                placeAfterTarget: destination.placeAfter
            ) else { return false }
            let selectionLocation = destination.placeAfter
                ? min((reordered as NSString).length, destination.range.location + destination.range.length)
                : destination.range.location
            insertText(reordered, replacementRange: NSRange(location: 0, length: (string as NSString).length))
            setSelectedRange(NSRange(location: selectionLocation, length: 0))
            return true
        }

        private func dropDestination(for sender: NSDraggingInfo) -> (range: NSRange, placeAfter: Bool)? {
            guard let rawRange = sender.draggingPasteboard.string(forType: .miniNotasListItem),
                  let sourceRange = Self.range(from: rawRange),
                  let location = characterLocation(forWindowLocation: sender.draggingLocation) else { return nil }
            if let targetRange = MarkdownListEditing.itemRange(in: string, cursor: location),
               MarkdownListEditing.canReorderItem(in: string, sourceRange: sourceRange, before: targetRange) {
                return (targetRange, isBelowMidpoint(of: targetRange, location: sender.draggingLocation))
            }
            if let previousSibling = MarkdownListEditing.previousSiblingItemRange(in: string, sourceRange: sourceRange, before: location) {
                return (previousSibling, true)
            }
            return nil
        }

        override func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            clearDropFeedback()
        }

        private func clearDropFeedback() {
            dropTargetRange = nil
            dropAfterTarget = false
        }

        private func dragPreviewImage(for range: NSRange) -> NSImage {
            let source = string as NSString
            let firstLineRange = source.lineRange(for: NSRange(location: range.location, length: 0))
            let line = source.substring(with: firstLineRange).trimmingCharacters(in: .newlines)
            let preview = String(line.prefix(72))
            let textAttributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: font?.pointSize ?? 17),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
            let textSize = (preview as NSString).size(withAttributes: textAttributes)
            let image = NSImage(size: NSSize(width: min(420, textSize.width + 26), height: max(28, textSize.height + 12)))
            image.lockFocus()
            NSColor.windowBackgroundColor.withAlphaComponent(0.82).setFill()
            NSBezierPath(roundedRect: NSRect(origin: .zero, size: image.size), xRadius: 6, yRadius: 6).fill()
            (preview as NSString).draw(at: NSPoint(x: 13, y: 6), withAttributes: textAttributes)
            image.unlockFocus()
            return image
        }

        private func characterLocation(for event: NSEvent) -> Int? {
            characterLocation(at: convert(event.locationInWindow, from: nil))
        }

        private func characterLocation(forWindowLocation windowLocation: NSPoint) -> Int? {
            characterLocation(at: convert(windowLocation, from: nil))
        }

        private func characterLocation(at point: NSPoint) -> Int? {
            guard let layoutManager, let textContainer else { return nil }
            let containerPoint = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
            return layoutManager.characterIndex(for: containerPoint, in: textContainer, fractionOfDistanceBetweenInsertionPoints: nil)
        }

        private func checklistStateRange(at point: NSPoint) -> NSRange? {
            guard let layoutManager, let textContainer else { return nil }
            let source = string as NSString
            var location = 0
            while location < source.length {
                let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
                defer { location = NSMaxRange(lineRange) }
                guard let stateRange = MarkdownListEditing.checklistStateRange(in: string, cursor: lineRange.location) else { continue }
                let glyphRange = layoutManager.glyphRange(forCharacterRange: NSRange(location: stateRange.location - 1, length: 3), actualCharacterRange: nil)
                var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
                rect.origin.x += textContainerOrigin.x
                rect.origin.y += textContainerOrigin.y
                let size = min(max(11, (font?.pointSize ?? 17) * 0.82), 16)
                let box = NSRect(x: rect.minX, y: rect.midY - size / 2 - 1.5, width: size, height: size)
                guard box.insetBy(dx: -4, dy: -4).contains(point) else { continue }
                return stateRange
            }
            return nil
        }

        private func toggleChecklist(at stateRange: NSRange) {
            let state = (string as NSString).substring(with: stateRange)
            let replacement = state.lowercased() == "x" ? " " : "x"
            let selection = selectedRange()
            insertText(replacement, replacementRange: stateRange)
            setSelectedRange(selection)
            needsDisplay = true
        }

        private func isOverListMarker(_ location: Int, in range: NSRange) -> Bool {
            let source = string as NSString
            let lineRange = source.lineRange(for: NSRange(location: range.location, length: 0))
            let line = source.substring(with: lineRange).trimmingCharacters(in: .newlines)
            guard let prefix = MarkdownListEditing.listPrefix(in: line) else { return false }
            return location - lineRange.location < (prefix as NSString).length
        }

        private func isBelowMidpoint(of range: NSRange, location: NSPoint) -> Bool {
            guard let layoutManager, let textContainer else { return false }
            let glyphRange = layoutManager.glyphRange(forCharacterRange: NSRange(location: range.location, length: 1), actualCharacterRange: nil)
            let rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            return location.y - textContainerOrigin.y < rect.midY
        }

        private static func range(from rawValue: String) -> NSRange? {
            let parts = rawValue.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2 else { return nil }
            return NSRange(location: parts[0], length: parts[1])
        }

        override func copy(_ sender: Any?) {
            guard let text = ClipboardEditing.selectedPlainText(in: string, range: selectedRange()) else { return }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
        }

        override func paste(_ sender: Any?) {
            guard let text = NSPasteboard.general.string(forType: .string) else {
                super.paste(sender)
                return
            }
            insertText(text, replacementRange: selectedRange())
        }

        override func insertTab(_ sender: Any?) {
            guard editorMode == .insert, adjustBulletIndent(by: 2) else {
                super.insertTab(sender)
                return
            }
        }

        override func insertBacktab(_ sender: Any?) {
            guard editorMode == .insert, adjustBulletIndent(by: -2) else {
                super.insertBacktab(sender)
                return
            }
        }

        private func adjustBulletIndent(by amount: Int) -> Bool {
            let source = string as NSString
            let selection = selectedRange()
            let lineRange = source.lineRange(for: NSRange(location: min(selection.location, source.length), length: 0))
            let line = source.substring(with: lineRange).trimmingCharacters(in: .newlines)
            guard MarkdownListEditing.listPrefix(in: line) != nil else { return false }
            if let prefix = MarkdownListEditing.orderedPrefix(in: line) {
                let replacement: String
                if amount > 0 {
                    replacement = MarkdownListEditing.nestedOrderedPrefix(in: line) ?? "  \(prefix)"
                } else {
                    replacement = MarkdownListEditing.outdentedOrderedPrefix(in: line) ?? prefix
                }
                let prefixRange = NSRange(location: lineRange.location, length: (prefix as NSString).length)
                insertText(replacement, replacementRange: prefixRange)
                let delta = (replacement as NSString).length - prefixRange.length
                setSelectedRange(NSRange(location: max(lineRange.location, selection.location + delta), length: selection.length))
                return true
            }
            if amount > 0 {
                insertText("  ", replacementRange: NSRange(location: lineRange.location, length: 0))
                setSelectedRange(NSRange(location: selection.location + 2, length: selection.length))
            } else {
                let leadingSpaces = line.prefix(while: { $0 == " " }).count
                let removal = min(2, leadingSpaces)
                guard removal > 0 else { return true }
                insertText("", replacementRange: NSRange(location: lineRange.location, length: removal))
                setSelectedRange(NSRange(location: max(lineRange.location, selection.location - removal), length: selection.length))
            }
            return true
        }

        override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
            guard editorMode != .normal else { return }
            super.drawInsertionPoint(in: rect, color: color, turnedOn: flag)
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            drawMarkdownDividers()
            drawChecklistBoxes()
            drawListDropIndicator()
            guard editorMode == .normal, window?.firstResponder === self,
                  let layoutManager, let textContainer else { return }
            let location = min(selectedRange().location, (string as NSString).length)
            var cursor: NSRect
            var cursorWidth: CGFloat
            if location < (string as NSString).length {
                let glyphIndex = layoutManager.glyphIndexForCharacter(at: location)
                cursor = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyphIndex, length: 1), in: textContainer)
                let character = (string as NSString).substring(with: NSRange(location: location, length: 1))
                cursorWidth = character == "\n" ? emptyLineCursorWidth : cursor.width
            } else if layoutManager.extraLineFragmentRect.height > 0 {
                cursor = layoutManager.extraLineFragmentRect
                cursorWidth = emptyLineCursorWidth
            } else if layoutManager.numberOfGlyphs > 0 {
                cursor = layoutManager.boundingRect(forGlyphRange: NSRange(location: layoutManager.numberOfGlyphs - 1, length: 1), in: textContainer)
                cursor.origin.x = cursor.maxX
                cursorWidth = emptyLineCursorWidth
            } else {
                cursor = NSRect(x: 0, y: 0, width: 8, height: font?.boundingRectForFont.height ?? 18)
                cursorWidth = emptyLineCursorWidth
            }
            cursor.origin.x += textContainerOrigin.x
            cursor.origin.y += textContainerOrigin.y
            cursor.size.width = max(1, cursorWidth)
            if cursor.height < 4 { cursor.size.height = font?.boundingRectForFont.height ?? 18 }
            NSColor.controlAccentColor.withAlphaComponent(0.42).setFill()
            cursor.fill()
        }

        private func drawMarkdownDividers() {
            guard let layoutManager, let textContainer else { return }
            let source = string as NSString
            let activeLine = source.lineRange(for: NSRange(location: min(selectedRange().location, source.length), length: 0))
            var location = 0
            while location < source.length {
                let range = source.lineRange(for: NSRange(location: location, length: 0))
                let line = source.substring(with: range).trimmingCharacters(in: .newlines)
                defer { location = NSMaxRange(range) }
                let isEditingThisLine = NSIntersectionRange(range, activeLine).length > 0 && editorMode == .insert
                guard MarkdownSyntax.isDivider(line), !isEditingThisLine else { continue }
                let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
                let visibleArea = enclosingScrollView?.documentVisibleRect ?? visibleRect
                let horizontalInset = textContainerInset.width
                rect.origin.x = visibleArea.minX + horizontalInset
                rect.origin.y += textContainerOrigin.y
                rect.origin.y = rect.midY
                // Render against the visible editor width rather than the glyph or
                // text-container width, both of which can shrink to the three markers.
                rect.size.width = max(0, visibleArea.width - horizontalInset * 2)
                rect.size.height = 1
                NSColor.separatorColor.setFill()
                rect.fill()
            }
        }

        private func drawChecklistBoxes() {
            guard let layoutManager, let textContainer else { return }
            let source = string as NSString
            let activeLine = source.lineRange(for: NSRange(location: min(selectedRange().location, source.length), length: 0))
            var location = 0
            while location < source.length {
                let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
                let line = source.substring(with: lineRange).trimmingCharacters(in: .newlines)
                defer { location = NSMaxRange(lineRange) }
                guard NSIntersectionRange(lineRange, activeLine).length == 0,
                      let regex = try? NSRegularExpression(pattern: #"^(\s*[-*+]\s+\[([ xX])\])"#),
                      let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) else { continue }

                let boxRange = NSRange(location: lineRange.location + match.range.length - 3, length: 3)
                let glyphRange = layoutManager.glyphRange(forCharacterRange: boxRange, actualCharacterRange: nil)
                var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
                rect.origin.x += textContainerOrigin.x
                rect.origin.y += textContainerOrigin.y
                let size = min(max(11, (font?.pointSize ?? 17) * 0.82), 16)
                let box = NSRect(x: rect.minX, y: rect.midY - size / 2 - 1.5, width: size, height: size)
                let path = NSBezierPath(roundedRect: box, xRadius: 2, yRadius: 2)
                NSColor.secondaryLabelColor.withAlphaComponent(0.72).setStroke()
                path.lineWidth = 1.2
                path.stroke()
                if source.substring(with: NSRange(location: lineRange.location + match.range.length - 2, length: 1)).lowercased() == "x" {
                    NSColor.controlAccentColor.setStroke()
                    let check = NSBezierPath()
                    check.move(to: NSPoint(x: box.minX + size * 0.2, y: box.midY))
                    // NSTextView uses a flipped vertical coordinate system.
                    check.line(to: NSPoint(x: box.minX + size * 0.42, y: box.maxY - size * 0.23))
                    check.line(to: NSPoint(x: box.maxX - size * 0.16, y: box.minY + size * 0.2))
                    check.lineWidth = 1.8
                    check.lineCapStyle = .round
                    check.lineJoinStyle = .round
                    check.stroke()
                }
            }
        }

        private func drawListDropIndicator() {
            guard let dropTargetRange, let layoutManager, let textContainer else { return }
            let lineRange = (string as NSString).lineRange(for: NSRange(location: dropTargetRange.location, length: 0))
            let glyphRange = layoutManager.glyphRange(forCharacterRange: lineRange, actualCharacterRange: nil)
            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            rect.origin.x += textContainerOrigin.x
            rect.origin.y += textContainerOrigin.y
            let y = dropAfterTarget ? rect.maxY : rect.minY
            let indicator = NSRect(x: rect.minX, y: y - 1, width: max(48, textContainer.size.width - rect.minX), height: 2)
            NSColor.controlAccentColor.withAlphaComponent(0.8).setFill()
            NSBezierPath(roundedRect: indicator, xRadius: 1, yRadius: 1).fill()
        }

        private var emptyLineCursorWidth: CGFloat {
            max(9, (font?.pointSize ?? 17) * 0.55)
        }
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: LiveMarkdownEditor
        weak var textView: NSTextView?
        var isStyling = false

        init(_ parent: LiveMarkdownEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard !isStyling, let textView else { return }
            parent.text = textView.string
            textView.window?.invalidateCursorRects(for: textView)
            restyle()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isStyling else { return }
            restyle()
        }

        func restyle() {
            guard let textView, let storage = textView.textStorage else { return }
            let fullRange = NSRange(location: 0, length: storage.length)
            let selectedLocation = min(textView.selectedRange().location, storage.length)
            let activeLine = (storage.string as NSString).lineRange(for: NSRange(location: selectedLocation, length: 0))
            let baseFont = NSFont.systemFont(ofSize: parent.fontSize)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = parent.lineSpacing
            paragraph.paragraphSpacing = 0

            isStyling = true
            storage.beginEditing()
            storage.setAttributes([
                .font: baseFont,
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph
            ], range: fullRange)

            enumerateLines(storage.string as NSString) { lineRange, line in
                styleLine(line, range: lineRange, active: NSIntersectionRange(lineRange, activeLine).length > 0, storage: storage)
            }
            storage.endEditing()
            isStyling = false
        }

        private func enumerateLines(_ source: NSString, body: (NSRange, String) -> Void) {
            var location = 0
            while location < source.length {
                let range = source.lineRange(for: NSRange(location: location, length: 0))
                body(range, source.substring(with: range).trimmingCharacters(in: .newlines))
                location = NSMaxRange(range)
            }
        }

        private func styleLine(_ line: String, range: NSRange, active: Bool, storage: NSTextStorage) {
            let nsLine = line as NSString
            // Only show the source markers while actively editing that line.
            if MarkdownSyntax.isDivider(line), !(active && parent.mode == .insert) {
                let dividerParagraph = NSMutableParagraphStyle()
                dividerParagraph.minimumLineHeight = max(16, parent.fontSize * 0.8)
                dividerParagraph.maximumLineHeight = max(16, parent.fontSize * 0.8)
                storage.addAttribute(.paragraphStyle, value: dividerParagraph, range: range)
                conceal(contentRange(range, lineLength: nsLine.length), in: storage)
                return
            }
            let headingPattern = #"^(#{1,6})\s+"#
            if let match = firstMatch(headingPattern, in: line) {
                let level = match.range(at: 1).length
                let scale: CGFloat = [1.8, 1.5, 1.3, 1.15, 1.0, 1.0][level - 1]
                storage.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: parent.fontSize * scale), range: contentRange(range, lineLength: nsLine.length))
                if !active { conceal(NSRange(location: range.location, length: match.range.length), in: storage) }
            }

            let checklist = firstMatch(#"^\s*[-*+]\s+\[[ xX]\]"#, in: line)
            if let bullet = firstMatch(#"^(\s*)[-*+]\s+"#, in: line) {
                let whitespace = bullet.range(at: 1).length
                let depth = CGFloat(whitespace / 2)
                let listParagraph = NSMutableParagraphStyle()
                listParagraph.lineSpacing = parent.lineSpacing
                listParagraph.paragraphSpacing = 0
                listParagraph.firstLineHeadIndent = 12 + depth * 18
                listParagraph.headIndent = 30 + depth * 18
                storage.addAttribute(.paragraphStyle, value: listParagraph, range: contentRange(range, lineLength: nsLine.length))

                if !active {
                    let marker = bullet.range.location + bullet.range(at: 1).length
                    if checklist != nil {
                        conceal(NSRange(location: range.location + marker, length: bullet.range.length - bullet.range(at: 1).length), in: storage)
                    } else if let glyphInfo = NSGlyphInfo(glyphName: "bullet", for: NSFont.systemFont(ofSize: parent.fontSize), baseString: "-") {
                        storage.addAttribute(.glyphInfo, value: glyphInfo, range: NSRange(location: range.location + marker, length: 1))
                    }
                }
            } else if let ordered = firstMatch(#"^(\s*)((?:\d+\.)+)\s+"#, in: line) {
                let whitespace = ordered.range(at: 1).length
                let markerWidth = ordered.range.length - whitespace
                let depth = CGFloat(whitespace / 2)
                let listParagraph = NSMutableParagraphStyle()
                listParagraph.lineSpacing = parent.lineSpacing
                listParagraph.paragraphSpacing = 0
                listParagraph.firstLineHeadIndent = 12 + depth * 18
                listParagraph.headIndent = 30 + depth * 18 + CGFloat(max(0, markerWidth - 3)) * parent.fontSize * 0.5
                storage.addAttribute(.paragraphStyle, value: listParagraph, range: contentRange(range, lineLength: nsLine.length))
            }

            if let checkbox = checklist, !active {
                let checkboxRange = NSRange(location: range.location + checkbox.range.length - 3, length: 3)
                storage.addAttribute(.foregroundColor, value: NSColor.clear, range: checkboxRange)
            }

            styleInline(#"\*\*(.+?)\*\*|__(.+?)__"#, in: line, lineRange: range, storage: storage, font: NSFont.boldSystemFont(ofSize: parent.fontSize), active: active)
            styleInline(#"(?<!\*)\*([^*]+?)\*(?!\*)|(?<!_)_([^_]+?)_(?!_)"#, in: line, lineRange: range, storage: storage, font: NSFontManager.shared.convert(NSFont.systemFont(ofSize: parent.fontSize), toHaveTrait: .italicFontMask), active: active)
            styleInline(#"`([^`]+)`"#, in: line, lineRange: range, storage: storage, font: NSFont.monospacedSystemFont(ofSize: parent.fontSize * 0.95, weight: .regular), active: active)
            styleLinks(in: line, lineRange: range, storage: storage, active: active)
            styleInternalLinks(in: line, lineRange: range, storage: storage, active: active)
            if let checklist, MarkdownListEditing.isChecklistCompleted(line) {
                let contentStart = range.location + checklist.range.length
                let contentLength = max(0, nsLine.length - checklist.range.length)
                storage.addAttribute(
                    .strikethroughStyle,
                    value: NSUnderlineStyle.single.rawValue,
                    range: NSRange(location: contentStart, length: contentLength)
                )
            }
        }

        private func styleInternalLinks(in line: String, lineRange: NSRange, storage: NSTextStorage, active: Bool) {
            guard !active,
                  let regex = try? NSRegularExpression(pattern: #"\[\[([^\]|]+)(?:\|([^\]]+))?\]\]"#) else { return }
            let source = line as NSString
            let linkAttributes: [NSAttributedString.Key: Any] = [
                .foregroundColor: NSColor.linkColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ]
            for match in regex.matches(in: line, range: NSRange(location: 0, length: source.length)) {
                let targetRange = match.range(at: 1)
                let aliasRange = match.range(at: 2)
                let visibleRange = aliasRange.location != NSNotFound ? aliasRange : targetRange
                let target = source.substring(with: targetRange)
                guard let url = InternalLinkEditing.url(for: target) else { continue }
                var attributes = linkAttributes
                attributes[.link] = url
                storage.addAttributes(attributes, range: NSRange(location: lineRange.location + visibleRange.location, length: visibleRange.length))
                let prefixLength = visibleRange.location - match.range.location
                conceal(NSRange(location: lineRange.location + match.range.location, length: prefixLength), in: storage)
                let suffixStart = NSMaxRange(visibleRange)
                conceal(NSRange(location: lineRange.location + suffixStart, length: NSMaxRange(match.range) - suffixStart), in: storage)
            }
        }

        private func styleLinks(in line: String, lineRange: NSRange, storage: NSTextStorage, active: Bool) {
            guard !active else { return }
            let source = line as NSString
            let fullRange = NSRange(location: 0, length: source.length)
            let linkAttributes: [NSAttributedString.Key: Any] = [
                .foregroundColor: NSColor.linkColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ]

            if let bareURLRegex = try? NSRegularExpression(pattern: #"https?://[^\s<>()]+"#) {
                for match in bareURLRegex.matches(in: line, range: fullRange) {
                    let value = source.substring(with: match.range)
                    guard let url = URL(string: value) else { continue }
                    var attributes = linkAttributes
                    attributes[.link] = url
                    storage.addAttributes(attributes, range: NSRange(location: lineRange.location + match.range.location, length: match.range.length))
                }
            }

            guard let markdownLinkRegex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\((https?://[^\s)]+)\)"#) else { return }
            for match in markdownLinkRegex.matches(in: line, range: fullRange) {
                let labelRange = match.range(at: 1)
                let urlRange = match.range(at: 2)
                guard labelRange.location != NSNotFound,
                      urlRange.location != NSNotFound,
                      let url = URL(string: source.substring(with: urlRange)) else { continue }
                var attributes = linkAttributes
                attributes[.link] = url
                let absoluteLabelRange = NSRange(location: lineRange.location + labelRange.location, length: labelRange.length)
                storage.addAttributes(attributes, range: absoluteLabelRange)
                conceal(NSRange(location: lineRange.location + match.range.location, length: labelRange.location - match.range.location), in: storage)
                let suffixStart = NSMaxRange(labelRange)
                conceal(NSRange(location: lineRange.location + suffixStart, length: NSMaxRange(match.range) - suffixStart), in: storage)
            }
        }

        private func styleInline(_ pattern: String, in line: String, lineRange: NSRange, storage: NSTextStorage, font: NSFont, active: Bool) {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
            for match in regex.matches(in: line, range: NSRange(location: 0, length: (line as NSString).length)) {
                let absolute = NSRange(location: lineRange.location + match.range.location, length: match.range.length)
                storage.addAttribute(.font, value: font, range: absolute)
                guard !active else { continue }
                for index in 1..<match.numberOfRanges where match.range(at: index).location != NSNotFound {
                    let content = match.range(at: index)
                    if content.location > match.range.location {
                        conceal(NSRange(location: lineRange.location + match.range.location, length: content.location - match.range.location), in: storage)
                    }
                    let contentEnd = NSMaxRange(content)
                    if contentEnd < NSMaxRange(match.range) {
                        conceal(NSRange(location: lineRange.location + contentEnd, length: NSMaxRange(match.range) - contentEnd), in: storage)
                    }
                    break
                }
            }
        }

        private func conceal(_ range: NSRange, in storage: NSTextStorage) {
            guard range.length > 0 else { return }
            storage.addAttributes([.foregroundColor: NSColor.clear, .font: NSFont.systemFont(ofSize: 0.1)], range: range)
        }

        private func contentRange(_ lineRange: NSRange, lineLength: Int) -> NSRange {
            NSRange(location: lineRange.location, length: min(lineRange.length, lineLength))
        }

        private func firstMatch(_ pattern: String, in string: String) -> NSTextCheckingResult? {
            try? NSRegularExpression(pattern: pattern).firstMatch(in: string, range: NSRange(location: 0, length: (string as NSString).length))
        }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            guard parent.mode != .insert else { return false }
            if let title = InternalLinkEditing.destination(from: link) {
                NotificationCenter.default.post(name: .openInternalLink, object: title)
                return true
            }
            guard let url = link as? URL else { return false }
            NSWorkspace.shared.open(url)
            return true
        }
    }
}

private extension NSPasteboard.PasteboardType {
    static let miniNotasListItem = NSPasteboard.PasteboardType("local.javier.mininotas.list-item")
}
