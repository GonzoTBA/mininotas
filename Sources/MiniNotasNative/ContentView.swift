import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    private enum FocusTarget: Hashable { case search, results, editor }

    @EnvironmentObject private var store: VaultStore
    @AppStorage("readerFontSize") private var readerFontSize = 17.0
    @AppStorage("readerLineSpacing") private var readerLineSpacing = 5.0
    @FocusState private var focus: FocusTarget?
    @State private var selectedResultID: String?
    @State private var pendingD = false
    @State private var pendingDCount = 1
    @State private var pendingChange = false
    @State private var pendingChangeCount = 1
    @State private var pendingReplace = false
    @State private var pendingReplaceCount = 1
    @State private var countPrefix = ""
    @State private var notePendingDeletion: VaultNote?
    @State private var showingDeleteConfirmation = false
    @State private var observedCalendarDay = Date()
    @State private var draggedTabID: String?
    private let calendarRefreshTimer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                HStack(spacing: 0) {
                leftSidebar
                    .frame(width: geometry.size.width * 0.19)
                    .frame(maxHeight: .infinity)
                Divider()
                workspace
                    .frame(width: geometry.size.width * 0.62)
                    .frame(maxHeight: .infinity)
                Divider()
                rightSidebar
                    .frame(width: geometry.size.width * 0.19)
                    .frame(maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            statusBar
        }
        .frame(minWidth: 850, maxWidth: .infinity, minHeight: 560, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .background(KeyEventMonitor(handler: handleGlobalKey))
        .toolbar {
            if #available(macOS 26.0, *) {
                ToolbarItem(placement: .principal) {
                    Text("MiniNotas").font(.headline)
                }
                .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .principal) {
                    Text("MiniNotas").font(.headline)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusSearch)) { _ in
            focus = .search
        }
        .onReceive(NotificationCenter.default.publisher(for: .createLinkedNote)) { _ in
            promptToCreateLinkedNote()
        }
        .onReceive(NotificationCenter.default.publisher(for: .openInternalLink)) { notification in
            guard let title = notification.object as? String else { return }
            store.openInternalLink(title)
            focus = .editor
        }
        .onChange(of: store.query) {
            selectedResultID = store.searchResults.first?.id
        }
        .onChange(of: store.renamingNoteID) {
            if store.renamingNoteID != nil { focus = nil }
        }
        .onReceive(calendarRefreshTimer) { refreshCalendarDay(with: $0) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshCalendarDay(with: Date())
        }
        .confirmationDialog(
            notePendingDeletion.map { L10n.format("delete_note_confirmation", $0.title) } ?? L10n.text("delete_note"),
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.text("delete_note"), role: .destructive) {
                if let notePendingDeletion { store.delete(notePendingDeletion) }
                notePendingDeletion = nil
            }
            Button(L10n.text("cancel"), role: .cancel) {
                notePendingDeletion = nil
            }
        }
    }

    private var leftSidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(store.vaultName).font(.headline).lineLimit(1)
                Spacer()
                Button(action: store.chooseVault) { Image(systemName: "folder") }
                    .buttonStyle(.plain)
                    .help(L10n.text("open_vault"))
            }
            HStack(spacing: 6) {
                TextField(L10n.text("search_notes"), text: $store.query)
                    .textFieldStyle(.roundedBorder)
                    .focused($focus, equals: .search)
                    .accessibilityIdentifier("searchField")
                    .onKeyPress(.downArrow) {
                        focusSearchResults()
                        return .handled
                    }
                    .onKeyPress(.tab) {
                        handleSearchTab()
                        return .handled
                    }
                Button {
                    store.searchInContent.toggle()
                } label: {
                    Image(systemName: "text.magnifyingglass")
                        .foregroundStyle(store.searchInContent ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.text("search_body_tooltip"))
                .accessibilityIdentifier("deepSearch")
                if !store.query.isEmpty {
                    Button {
                        store.query = ""
                        focus = .search
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(L10n.text("clear_search"))
                    .accessibilityIdentifier("clearSearch")
                }
            }

            if store.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(L10n.format("vault_notes_count", store.notes.count))
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
                Spacer()
            } else {
                List(store.searchResults, selection: $selectedResultID) { result in
                    let note = result.note
                    VStack(alignment: .leading, spacing: 2) {
                        Text(note.title).lineLimit(1)
                        Text(note.relativePath).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        if let snippet = result.snippet {
                            Text(snippet).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .contentShape(Rectangle())
                    .tag(note.id)
                    .simultaneousGesture(TapGesture().onEnded { openSearchResult(note) })
                    .contextMenu {
                        Button {
                            print(note)
                        } label: {
                            Label(L10n.text("print_note"), systemImage: "printer")
                        }
                        Button {
                            exportPDF(note)
                        } label: {
                            Label(L10n.text("export_pdf"), systemImage: "doc.richtext")
                        }
                        Divider()
                        if !note.isEncrypted {
                            Button {
                                store.encrypt(note)
                            } label: {
                                Label(L10n.text("encrypt_replace"), systemImage: "lock.fill")
                            }
                        }
                        Button {
                            requestRename(of: note)
                        } label: {
                            Label(L10n.text("rename_note"), systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            requestDeletion(of: note)
                        } label: {
                            Label(L10n.text("delete_note"), systemImage: "trash")
                        }
                    }
                }
                .listStyle(.sidebar)
                .focused($focus, equals: .results)
                .accessibilityIdentifier("searchResults")
                .onKeyPress(.return) {
                    openSelectedSearchResult()
                    return .handled
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var workspace: some View {
        VStack(spacing: 0) {
            tabBar
            Divider()
            if let note = store.activeNote {
                if let index = store.activeNoteIndex {
                    VStack(alignment: .leading, spacing: 12) {
                        if shouldShowSyntheticTitle(note) {
                            Group {
                                if store.renamingNoteID == note.id {
                                    SelectedTitleField(
                                        text: $store.titleDraft,
                                        fontSize: readerFontSize * 1.8
                                    ) {
                                        store.commitNewNoteTitle(noteID: note.id)
                                    }
                                } else {
                                    Text(note.note.title)
                                        .font(.system(size: readerFontSize * 1.8, weight: .bold))
                                }
                            }
                                .frame(maxWidth: 754, alignment: .leading)
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, 48)
                        }
                        LiveMarkdownEditor(
                            text: $store.openNotes[index].content,
                            fontSize: readerFontSize,
                            lineSpacing: readerLineSpacing,
                            mode: store.mode,
                            autofocus: store.renamingNoteID != note.id
                        )
                        .accessibilityIdentifier("noteEditor")
                        .onChange(of: store.openNotes[index].content) {
                            store.scheduleSave(noteID: note.id)
                        }
                    }
                    .padding(.vertical, 32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            } else {
                ContentUnavailableView(
                    store.vaultURL == nil ? L10n.text("open_vault") : L10n.text("select_note"),
                    systemImage: "doc.text",
                    description: Text(store.vaultURL == nil ? L10n.text("select_vault_help") : L10n.text("select_note_help"))
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(store.openNotes) { tab in
                    HStack(spacing: 7) {
                        Button {
                            store.selectTab(tab.id)
                            focus = nil
                        } label: {
                            Text(tab.note.title + (tab.isDirty ? " •" : ""))
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                        Button { store.close(tab.id) } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain).font(.caption2)
                    }
                    .padding(.horizontal, 12).frame(height: 38)
                    .background(tab.id == store.activeNoteID ? Color(nsColor: .selectedContentBackgroundColor).opacity(0.08) : .clear)
                    .overlay(alignment: .bottom) {
                        if tab.id == store.activeNoteID {
                            Rectangle().fill(Color.accentColor).frame(height: 2)
                        }
                    }
                    .onDrag {
                        draggedTabID = tab.id
                        return NSItemProvider(object: tab.id as NSString)
                    }
                    .onDrop(
                        of: [.plainText],
                        delegate: TabDropDelegate(
                            destinationID: tab.id,
                            draggedTabID: $draggedTabID,
                            move: store.moveTab
                        )
                    )
                    .contextMenu {
                        Button {
                            promptToCreateLinkedNote(from: tab.id)
                        } label: {
                            Label(L10n.text("create_linked_note"), systemImage: "link.badge.plus")
                        }
                        Divider()
                        Button {
                            print(tab.note)
                        } label: {
                            Label(L10n.text("print_note"), systemImage: "printer")
                        }
                        Button {
                            exportPDF(tab.note)
                        } label: {
                            Label(L10n.text("export_pdf"), systemImage: "doc.richtext")
                        }
                        Divider()
                        if !tab.note.isEncrypted {
                            Button {
                                store.encrypt(tab.note)
                            } label: {
                                Label(L10n.text("encrypt_replace"), systemImage: "lock.fill")
                            }
                        }
                        Button {
                            requestRename(of: tab.note)
                        } label: {
                            Label(L10n.text("rename_note"), systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            requestDeletion(of: tab.note)
                        } label: {
                            Label(L10n.text("delete_note"), systemImage: "trash")
                        }
                    }
                    Divider()
                }
            }
        }
        .frame(height: 38)
    }

    private var rightSidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("calendar")).font(.headline)
            CalendarGridView(selectedDate: $store.selectedDate)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("calendar")
            Button(L10n.text("open_daily"), action: store.openDailyNote)
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)
                .disabled(store.vaultURL == nil)
            Spacer()
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func refreshCalendarDay(with date: Date) {
        let calendar = Calendar.autoupdatingCurrent
        let shouldAdvance = CalendarDayTracking.shouldAdvanceSelectedDate(
            selectedDate: store.selectedDate,
            observedDay: observedCalendarDay,
            currentDate: date,
            calendar: calendar
        )
        guard !calendar.isDate(observedCalendarDay, inSameDayAs: date) else { return }
        observedCalendarDay = date
        if shouldAdvance { store.selectedDate = date }
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            Button(modeLabel) {
                switch store.mode {
                case .reading:
                    enterInsertMode()
                case .insert:
                    enterNormalMode()
                case .normal:
                    enterInsertMode()
                }
            }
            .buttonStyle(.plain)
            .font(.system(.caption2, design: .monospaced)).foregroundStyle(.tint)
            Text(modeHint)
            Spacer()
            SettingsLink {
                Image(systemName: "textformat.size")
            }
            .buttonStyle(.plain)
            .help(L10n.text("font_size"))
            Text("\(Int(readerFontSize)) pt")
            Text(store.message)
            if let note = store.activeNote { Text(note.note.relativePath).lineLimit(1) }
        }
        .font(.caption2).foregroundStyle(.secondary)
        .padding(.horizontal, 12).frame(height: 27)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .top) { Divider() }
    }

    private func focusSearchResults() {
        guard !store.searchResults.isEmpty else { return }
        if selectedResultID == nil { selectedResultID = store.searchResults.first?.id }
        focus = .results
    }

    private func requestDeletion(of note: VaultNote) {
        notePendingDeletion = note
        showingDeleteConfirmation = true
    }

    private func requestRename(of note: VaultNote) {
        NoteRenamePrompt.present(currentTitle: note.title) { title in
            guard let title else { return }
            _ = store.rename(noteID: note.id, to: title)
        }
    }

    private func promptToCreateLinkedNote(from noteID: String? = nil) {
        let sourceNoteID = noteID ?? store.activeNoteID
        guard let sourceNoteID,
              let source = store.openNotes.first(where: { $0.id == sourceNoteID }) else { return }
        NoteLinkPrompt.present { title in
            guard let title else { return }
            let range: NSRange
            if let editor = findMarkdownEditor(in: NSApp.keyWindow?.contentView),
               store.activeNoteID == sourceNoteID {
                range = editor.selectedRange()
            } else {
                range = NSRange(location: (source.content as NSString).length, length: 0)
            }
            guard store.createLinkedNote(title: title, from: sourceNoteID, replacing: range) != nil else { return }
            focus = .editor
        }
    }

    private func print(_ note: VaultNote) {
        guard let openNote = store.openNotes.first(where: { $0.id == note.id }) else {
            store.open(note)
            DispatchQueue.main.async {
                if let activeNote = store.activeNote { NotePrintService.print(note: activeNote) }
            }
            return
        }
        NotePrintService.print(note: openNote)
    }

    private func exportPDF(_ note: VaultNote) {
        guard let openNote = store.openNotes.first(where: { $0.id == note.id }) else {
            store.open(note)
            DispatchQueue.main.async {
                if let activeNote = store.activeNote { NotePrintService.exportPDF(note: activeNote) }
            }
            return
        }
        NotePrintService.exportPDF(note: openNote)
    }

    private func handleSearchTab() {
        switch SearchFocusRouting.tabDestination(query: store.query, hasResults: !store.searchResults.isEmpty) {
        case .editor:
            guard store.activeNote != nil else { return }
            focus = .editor
            DispatchQueue.main.async {
                guard let window = NSApp.keyWindow,
                      let editor = findMarkdownEditor(in: window.contentView) else { return }
                window.makeFirstResponder(editor)
            }
        case .results:
            focusSearchResults()
        case .unchanged:
            break
        }
    }

    private func findMarkdownEditor(in view: NSView?) -> NSTextView? {
        guard let view else { return nil }
        if let editor = view as? LiveMarkdownEditor.ModalTextView { return editor }
        for subview in view.subviews {
            if let editor = findMarkdownEditor(in: subview) { return editor }
        }
        return nil
    }

    private func openSelectedSearchResult() {
        guard let selectedResultID,
              let result = store.searchResults.first(where: { $0.id == selectedResultID }) else { return }
        openSearchResult(result.note)
    }

    private func openSearchResult(_ note: VaultNote) {
        selectedResultID = note.id
        store.open(note)
        focus = nil
    }

    private func shouldShowSyntheticTitle(_ note: OpenNote) -> Bool {
        guard let firstContentLine = note.content.split(whereSeparator: \.isNewline).first else { return true }
        let firstLine = firstContentLine.trimmingCharacters(in: .whitespaces)
        guard firstLine.hasPrefix("# ") else { return true }
        return String(firstLine.dropFirst(2)).localizedCaseInsensitiveCompare(note.note.title) != .orderedSame
    }

    private func enterInsertMode() {
        store.enterInsertMode()
        DispatchQueue.main.async { focus = .editor }
    }

    private func enterNormalMode() {
        pendingD = false
        pendingChange = false
        pendingReplace = false
        countPrefix = ""
        store.enterNormalMode()
        DispatchQueue.main.async { focus = .editor }
    }

    private func finishEditing() {
        pendingD = false
        pendingChange = false
        store.finishEditing()
        focus = nil
    }

    private func handleEscape() {
        if store.mode == .insert { enterNormalMode() }
        else if store.mode == .normal { store.saveActive() }
    }

    private func handleGlobalKey(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command),
           let editor = NSApp.keyWindow?.firstResponder as? LiveMarkdownEditor.ModalTextView,
           let key = event.charactersIgnoringModifiers?.lowercased() {
            switch key {
            case "c":
                editor.copy(nil)
                return true
            case "v":
                store.enterInsertMode()
                editor.paste(nil)
                return true
            case "l":
                // Defer the edit until AppKit has completed processing this key event.
                // This keeps text storage changes separate from its active layout pass.
                DispatchQueue.main.async { [weak editor] in
                    editor?.insertChecklist()
                }
                return true
            default:
                break
            }
        }
        if event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "c",
           let textView = NSApp.keyWindow?.firstResponder as? NSTextView,
           CopyEditing.hasCopyableSelection(textView.selectedRange()) {
            textView.copy(nil)
            return true
        }
        if event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "w",
           let activeNoteID = store.activeNoteID {
            store.close(activeNoteID)
            return true
        }
        if event.modifierFlags.contains(.command),
           let digit = event.charactersIgnoringModifiers?.first?.wholeNumberValue,
           (1...9).contains(digit), store.openNotes.indices.contains(digit - 1) {
            store.selectTab(store.openNotes[digit - 1].id)
            return true
        }

        let firstResponderIsFieldEditor = (NSApp.keyWindow?.firstResponder as? NSTextView)?.isFieldEditor == true
        if KeyRouting.shouldPassThroughToTextInput(
            searchOrResultsFocused: focus == .search || focus == .results,
            firstResponderIsFieldEditor: firstResponderIsFieldEditor
        ) {
            return false
        }

        if event.modifierFlags.contains(.control), store.mode == .normal,
           let textView = NSApp.keyWindow?.firstResponder as? NSTextView {
            switch event.keyCode {
            case 3: textView.pageDown(nil) // Ctrl+F
            case 11: textView.pageUp(nil) // Ctrl+B
            case 2: moveHalfPage(in: textView, down: true) // Ctrl+D
            case 32: moveHalfPage(in: textView, down: false) // Ctrl+U
            default: return false
            }
            return true
        }
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }

        if store.mode != .reading, event.keyCode == 53 {
            handleEscape()
            return true
        }

        if store.mode == .normal, let textView = NSApp.keyWindow?.firstResponder as? NSTextView {
            return handleVimNormalKey(event, in: textView)
        }

        guard store.mode == .normal, store.activeNote != nil,
              event.charactersIgnoringModifiers?.lowercased() == "i",
              focus != .search,
              focus != .results,
              !(NSApp.keyWindow?.firstResponder is NSTextField) else { return false }
        enterInsertMode()
        return true
    }

    private func handleVimNormalKey(_ event: NSEvent, in textView: NSTextView) -> Bool {
        let key = event.charactersIgnoringModifiers ?? ""

        if pendingReplace {
            pendingReplace = false
            replaceCharacters(in: textView, with: key, count: pendingReplaceCount)
            pendingReplaceCount = 1
            return true
        }

        if key.count == 1, let digit = key.first?.wholeNumberValue,
           digit != 0 || !countPrefix.isEmpty {
            countPrefix.append(String(digit))
            return true
        }

        let count = max(1, Int(countPrefix) ?? 1)
        countPrefix = ""
        if key != "d" { pendingD = false }
        if key != "c" && !(key == "w" && pendingChange) { pendingChange = false }
        switch key {
        case "i": enterInsertMode()
        case "a":
            let appendPosition = VimEditing.appendPosition(in: textView.string, cursor: textView.selectedRange().location)
            textView.setSelectedRange(NSRange(location: appendPosition, length: 0))
            enterInsertMode()
        case "h": repeatCommand(count) { textView.moveLeft(nil) }
        case "j": repeatCommand(count) { textView.moveDown(nil) }
        case "k": repeatCommand(count) { textView.moveUp(nil) }
        case "l": repeatCommand(count) { textView.moveRight(nil) }
        case "w":
            if pendingChange {
                if let range = VimEditing.changeWordRange(
                    in: textView.string,
                    cursor: textView.selectedRange().location,
                    count: pendingChangeCount
                ) {
                    textView.setSelectedRange(range)
                    enterInsertMode()
                }
                pendingChange = false
                pendingChangeCount = 1
            } else {
                repeatCommand(count) { textView.moveWordForward(nil) }
            }
        case "b": repeatCommand(count) { textView.moveWordBackward(nil) }
        case "0": textView.moveToBeginningOfLine(nil)
        case "$": textView.moveToEndOfLine(nil)
        case "x": repeatCommand(count) { textView.deleteForward(nil) }
        case "r", "R":
            pendingReplace = true
            pendingReplaceCount = count
        case "o":
            textView.moveToEndOfLine(nil)
            textView.insertNewline(nil)
            enterInsertMode()
        case "O":
            textView.moveToBeginningOfLine(nil)
            textView.insertText("\n", replacementRange: textView.selectedRange())
            textView.moveLeft(nil)
            enterInsertMode()
        case "d":
            if pendingD {
                let range = VimEditing.lineRange(
                    in: textView.string,
                    cursor: textView.selectedRange().location,
                    count: pendingDCount
                )
                textView.insertText("", replacementRange: range)
                pendingD = false
                pendingDCount = 1
            } else {
                pendingD = true
                pendingDCount = count
            }
        case "c":
            pendingChange = true
            pendingChangeCount = count
        default:
            return key.count == 1
        }
        return true
    }

    private func repeatCommand(_ count: Int, _ command: () -> Void) {
        for _ in 0..<count { command() }
    }

    private func moveHalfPage(in textView: NSTextView, down: Bool) {
        guard let scrollView = textView.enclosingScrollView else { return }
        let lineHeight = max(1, textView.font?.boundingRectForFont.height ?? CGFloat(readerFontSize))
        let lines = max(1, Int(scrollView.contentView.bounds.height / lineHeight / 2))
        repeatCommand(lines) {
            if down { textView.moveDown(nil) }
            else { textView.moveUp(nil) }
        }
        textView.scrollRangeToVisible(textView.selectedRange())
    }

    private func replaceCharacters(in textView: NSTextView, with replacement: String, count: Int) {
        guard replacement.count == 1 else { return }
        let location = textView.selectedRange().location
        guard let range = VimEditing.replacementRange(in: textView.string, cursor: location, count: count) else { return }
        textView.insertText(String(repeating: replacement, count: range.length), replacementRange: range)
        textView.setSelectedRange(NSRange(location: location + range.length - 1, length: 0))
    }

    private var modeLabel: String {
        switch store.mode {
        case .reading: L10n.text("mode_reading")
        case .normal: L10n.text("mode_normal")
        case .insert: L10n.text("mode_insert")
        }
    }

    private var modeHint: String {
        guard store.activeNote != nil else { return "" }
        return switch store.mode {
        case .reading: L10n.text("edit_hint")
        case .normal: L10n.text("vim_normal_hint")
        case .insert: L10n.text("insert_hint")
        }
    }
}

private struct TabDropDelegate: DropDelegate {
    let destinationID: String
    @Binding var draggedTabID: String?
    let move: (String, String) -> Void

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        defer { draggedTabID = nil }
        guard let draggedTabID, draggedTabID != destinationID else { return false }
        move(draggedTabID, destinationID)
        return true
    }
}

extension Notification.Name {
    static let focusSearch = Notification.Name("MiniNotas.focusSearch")
    static let createLinkedNote = Notification.Name("MiniNotas.createLinkedNote")
    static let openInternalLink = Notification.Name("MiniNotas.openInternalLink")
}
