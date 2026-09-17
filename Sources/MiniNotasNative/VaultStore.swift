import AppKit
import Darwin
import Foundation

@MainActor
final class VaultStore: ObservableObject {
    @Published private(set) var vaultURL: URL?
    @Published private(set) var notes: [VaultNote] = []
    @Published var openNotes: [OpenNote] = []
    @Published var activeNoteID: String?
    @Published var query = "" { didSet { refreshSearchResults() } }
    @Published var searchInContent = false { didSet { refreshSearchResults() } }
    @Published private(set) var searchResults: [NoteSearchResult] = []
    @Published var selectedDate = Date()
    @Published var mode: EditorMode = .normal
    @Published var message = ""
    @Published var renamingNoteID: String?
    @Published var titleDraft = ""

    private let defaults: UserDefaults
    private let observesExternalChanges: Bool
    private let vaultKey = "native.vaultPath"
    private let tabsKey = "native.openTabs"
    private let activeKey = "native.activeTab"
    private let provisionalKey = "native.provisionalNotes"
    private var pendingSaves: [String: Task<Void, Never>] = [:]
    private var pendingVaultRefresh: Task<Void, Never>?
    private var provisionalNoteIDs: Set<String> = []
    private var encryptionPasswords: [String: String] = [:]
    private var vaultWatcher: DispatchSourceFileSystemObject?
    private var mostRecentInternalWrite = Date.distantPast

    var vaultName: String { vaultURL?.lastPathComponent ?? "MiniNotas" }

    var filteredNotes: [VaultNote] {
        searchResults.map(\.note)
    }

    private func refreshSearchResults() {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else {
            searchResults = []
            return
        }
        searchResults = notes.compactMap { note in
            let metadataMatches = NoteSearchMatching.matches(query: needle, in: "\(note.title) \(note.relativePath)")
            guard searchInContent else {
                return metadataMatches ? NoteSearchResult(note: note, snippet: nil) : nil
            }
            let content = try? String(contentsOfFile: note.path, encoding: .utf8)
            let completeNote = [note.title, note.relativePath, content ?? ""].joined(separator: " ")
            guard NoteSearchMatching.matches(query: needle, in: completeNote) else { return nil }
            let terms = needle.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            let matchingLine = content?
                .split(whereSeparator: \.isNewline)
                .first { line in
                    terms.contains { NoteSearchMatching.matches(query: $0, in: String(line)) }
                }
            let snippet = matchingLine.map { String($0).trimmingCharacters(in: .whitespaces) }
            return NoteSearchResult(note: note, snippet: snippet)
        }
    }

    var activeNote: OpenNote? {
        guard let activeNoteID else { return nil }
        return openNotes.first(where: { $0.id == activeNoteID })
    }

    var activeNoteIndex: Int? {
        guard let activeNoteID else { return nil }
        return openNotes.firstIndex(where: { $0.id == activeNoteID })
    }

    init(defaults: UserDefaults = .standard, observesExternalChanges: Bool? = nil) {
        self.defaults = defaults
        self.observesExternalChanges = observesExternalChanges
            ?? !Bundle.allBundles.contains(where: { $0.bundleURL.pathExtension == "xctest" })
        restoreVault()
    }

    deinit {
        pendingVaultRefresh?.cancel()
        vaultWatcher?.cancel()
    }

    func chooseVault() {
        let panel = NSOpenPanel()
        panel.title = L10n.text("open_vault_title")
        panel.prompt = L10n.text("open")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if let vaultURL { panel.directoryURL = vaultURL }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        loadVault(url, restoreTabs: false)
    }

    func loadVault(_ url: URL, restoreTabs: Bool) {
        vaultURL = url.standardizedFileURL
        defaults.set(vaultURL?.path, forKey: vaultKey)
        scanNotes()
        startWatchingVault()
        if restoreTabs { restoreOpenTabs() }
        else {
            openNotes = []
            activeNoteID = nil
            persistTabs()
        }
        message = L10n.format("notes_count", notes.count)
    }

    func open(_ note: VaultNote) {
        if note.isEncrypted {
            MeldPasswordPrompt.unlock(noteTitle: note.title) { [weak self] password in
                guard let self, let password else { return }
                self.openEncrypted(note, password: password)
            }
            return
        }
        openPlain(note)
    }

    private func openPlain(_ note: VaultNote) {
        if !openNotes.contains(where: { $0.id == note.id }) {
            do {
                let content = try String(contentsOfFile: note.path, encoding: .utf8)
                openNotes.append(OpenNote(note: note, content: content, savedContent: content))
            } catch {
                message = L10n.text("note_open_failed")
                return
            }
        }
        activeNoteID = note.id
        mode = .normal
        persistTabs()
    }

    private func openEncrypted(_ note: VaultNote, password: String) {
        if !openNotes.contains(where: { $0.id == note.id }) {
            do {
                let data = try Data(contentsOf: URL(fileURLWithPath: note.path))
                let content = try MeldEncryption.decrypt(data, password: password)
                openNotes.append(OpenNote(note: note, content: content, savedContent: content))
                encryptionPasswords[note.id] = password
            } catch {
                message = error.localizedDescription
                return
            }
        }
        activeNoteID = note.id
        mode = .normal
        persistTabs()
    }

    func selectTab(_ noteID: String) {
        activeNoteID = noteID
        mode = .normal
        persistTabs()
    }

    func moveTab(_ sourceID: String, before destinationID: String) {
        guard sourceID != destinationID,
              let sourceIndex = openNotes.firstIndex(where: { $0.id == sourceID }),
              let destinationIndex = openNotes.firstIndex(where: { $0.id == destinationID }) else { return }

        let tab = openNotes.remove(at: sourceIndex)
        let insertionIndex = sourceIndex < destinationIndex ? destinationIndex - 1 : destinationIndex
        openNotes.insert(tab, at: insertionIndex)
        persistTabs()
    }

    func openInternalLink(_ target: String) {
        let normalizedTarget = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedTarget.isEmpty else { return }
        let matchingNote = notes.first {
            $0.title.localizedCaseInsensitiveCompare(normalizedTarget) == .orderedSame
                || URL(fileURLWithPath: $0.relativePath).deletingPathExtension().path.localizedCaseInsensitiveCompare(normalizedTarget) == .orderedSame
        }
        guard let matchingNote else { return }
        open(matchingNote)
    }

    func close(_ noteID: String) {
        guard let index = openNotes.firstIndex(where: { $0.id == noteID }) else { return }
        pendingSaves[noteID]?.cancel()
        encryptionPasswords[noteID] = nil
        if provisionalNoteIDs.contains(noteID),
           openNotes[index].content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            try? FileManager.default.removeItem(atPath: openNotes[index].note.path)
            openNotes.remove(at: index)
            notes.removeAll { $0.id == noteID }
            provisionalNoteIDs.remove(noteID)
            if renamingNoteID == noteID {
                renamingNoteID = nil
                titleDraft = ""
            }
            if activeNoteID == noteID {
                activeNoteID = openNotes.indices.contains(index) ? openNotes[index].id : openNotes.last?.id
            }
            mode = .normal
            persistTabs()
            return
        }
        save(noteID: noteID)
        openNotes.remove(at: index)
        if activeNoteID == noteID {
            activeNoteID = openNotes.indices.contains(index) ? openNotes[index].id : openNotes.last?.id
        }
        mode = .normal
        persistTabs()
    }

    func delete(_ note: VaultNote, moveToTrash: Bool = true) {
        let url = URL(fileURLWithPath: note.path)
        do {
            if moveToTrash {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            } else {
                try FileManager.default.removeItem(at: url)
            }
        } catch {
            message = L10n.text("note_delete_failed")
            return
        }

        pendingSaves[note.id]?.cancel()
        pendingSaves[note.id] = nil
        encryptionPasswords[note.id] = nil
        if let index = openNotes.firstIndex(where: { $0.id == note.id }) {
            openNotes.remove(at: index)
            if activeNoteID == note.id {
                activeNoteID = openNotes.indices.contains(index) ? openNotes[index].id : openNotes.last?.id
            }
        }
        notes.removeAll { $0.id == note.id }
        provisionalNoteIDs.remove(note.id)
        if renamingNoteID == note.id {
            renamingNoteID = nil
            titleDraft = ""
        }
        mode = .normal
        message = L10n.text("note_deleted")
        persistTabs()
    }

    func updateActiveContent(_ content: String) {
        guard let index = openNotes.firstIndex(where: { $0.id == activeNoteID }) else { return }
        openNotes[index].content = content
    }

    func saveActive() {
        guard let index = openNotes.firstIndex(where: { $0.id == activeNoteID }) else { return }
        do {
            try write(openNotes[index].content, for: openNotes[index].note)
            openNotes[index].savedContent = openNotes[index].content
            message = L10n.text("saved")
        } catch {
            message = L10n.text("save_failed")
        }
    }

    func scheduleSave(noteID: String) {
        if let note = openNotes.first(where: { $0.id == noteID }),
           !note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // A new note only needs to be recorded in the restored session once.
            if provisionalNoteIDs.remove(noteID) != nil {
                persistTabs()
            }
        }
        pendingSaves[noteID]?.cancel()
        pendingSaves[noteID] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1_200))
            guard !Task.isCancelled else { return }
            self?.save(noteID: noteID)
        }
    }

    private func save(noteID: String) {
        guard let index = openNotes.firstIndex(where: { $0.id == noteID }), openNotes[index].isDirty else { return }
        do {
            try write(openNotes[index].content, for: openNotes[index].note)
            openNotes[index].savedContent = openNotes[index].content
            // Autosave should not cause a visible SwiftUI update while the user is typing.
        } catch {
            message = L10n.text("save_failed")
        }
        pendingSaves[noteID] = nil
    }

    func enterInsertMode() {
        guard activeNote != nil else { return }
        mode = .insert
    }

    func enterNormalMode() {
        guard activeNote != nil else { return }
        mode = .normal
    }

    func finishEditing() {
        saveActive()
        mode = .normal
    }

    func persistSession() {
        persistTabs()
    }

    func openDailyNote() {
        guard let vaultURL else { return }
        let filename = GermanDate.filename(for: selectedDate)
        let url = vaultURL.appendingPathComponent(filename)
        if !FileManager.default.fileExists(atPath: url.path) {
            let initial = ""
            do { try initial.write(to: url, atomically: true, encoding: .utf8) }
            catch { message = L10n.text("daily_create_failed"); return }
            scanNotes()
        }
        if let note = notes.first(where: { $0.path == url.path }) { open(note) }
    }

    func encrypt(_ note: VaultNote) {
        guard !note.isEncrypted else { return }
        MeldPasswordPrompt.encrypt(noteTitle: note.title) { [weak self] password in
            guard let self, let password else { return }
            self.encrypt(note, password: password)
        }
    }

    private func encrypt(_ note: VaultNote, password: String) {
        let content: String
        if let open = openNotes.first(where: { $0.id == note.id }) {
            content = open.content
        } else if let fileContent = try? String(contentsOfFile: note.path, encoding: .utf8) {
            content = fileContent
        } else {
            message = L10n.text("note_open_failed")
            return
        }
        let oldURL = URL(fileURLWithPath: note.path)
        let encryptedURL = oldURL.deletingPathExtension().appendingPathExtension("mdenc")
        guard !FileManager.default.fileExists(atPath: encryptedURL.path) else {
            message = "Ya existe una nota cifrada con ese nombre."
            return
        }
        do {
            let data = try MeldEncryption.encrypt(content, password: password)
            try data.write(to: encryptedURL, options: .atomic)
            try FileManager.default.removeItem(at: oldURL)
        } catch {
            message = error.localizedDescription
            return
        }
        let encrypted = VaultNote(path: encryptedURL.path, relativePath: note.relativePath.replacingOccurrences(of: ".md", with: ".mdenc"))
        if let index = notes.firstIndex(where: { $0.id == note.id }) { notes[index] = encrypted }
        if let index = openNotes.firstIndex(where: { $0.id == note.id }) {
            openNotes[index].note = encrypted
            openNotes[index].savedContent = content
            encryptionPasswords[note.id] = nil
            encryptionPasswords[encrypted.id] = password
        }
        if activeNoteID == note.id { activeNoteID = encrypted.id }
        notes.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        refreshSearchResults()
        persistTabs()
    }

    func refreshVaultContents() {
        scanNotes()
    }

    func createNote() {
        guard let vaultURL else { return }
        let url = NoteNaming.availableURL(in: vaultURL, baseName: L10n.text("untitled_note"))
        do {
            try "".write(to: url, atomically: true, encoding: .utf8)
        } catch {
            message = L10n.text("note_create_failed")
            return
        }
        scanNotes()
        let canonicalPath = url.standardizedFileURL.path
        let note = notes.first(where: { URL(fileURLWithPath: $0.path).standardizedFileURL.path == canonicalPath })
            ?? VaultNote(path: canonicalPath, relativePath: url.lastPathComponent)
        if !notes.contains(where: { $0.id == note.id }) {
            notes.append(note)
            notes.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
        open(note)
        enterInsertMode()
        provisionalNoteIDs.insert(note.id)
        renamingNoteID = note.id
        titleDraft = note.title
        persistTabs()
    }

    @discardableResult
    func createLinkedNote(title rawTitle: String, from sourceNoteID: String, replacing range: NSRange) -> VaultNote? {
        guard let vaultURL,
              let sourceIndex = openNotes.firstIndex(where: { $0.id == sourceNoteID }) else { return nil }
        var title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.lowercased().hasSuffix(".md") { title.removeLast(3) }
        title = title.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        let url = NoteNaming.availableURL(in: vaultURL, baseName: title)
        do {
            try "".write(to: url, atomically: true, encoding: .utf8)
        } catch {
            message = L10n.text("note_create_failed")
            return nil
        }

        scanNotes()
        let canonicalPath = url.standardizedFileURL.path
        let linkedNote = notes.first(where: { URL(fileURLWithPath: $0.path).standardizedFileURL.path == canonicalPath })
            ?? VaultNote(path: canonicalPath, relativePath: url.lastPathComponent)
        guard let updatedContent = InternalLinkEditing.insertingLink(
            to: linkedNote.title,
            in: openNotes[sourceIndex].content,
            replacing: range
        ) else { return nil }
        openNotes[sourceIndex].content = updatedContent
        scheduleSave(noteID: sourceNoteID)
        open(linkedNote)
        enterInsertMode()
        return linkedNote
    }

    func commitNewNoteTitle(noteID: String) {
        guard renamingNoteID == noteID,
              let oldNote = notes.first(where: { $0.id == noteID }) else { return }
        let titleWasChanged = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            .localizedCaseInsensitiveCompare(oldNote.title) != .orderedSame
        guard let renamedID = rename(noteID: noteID, to: titleDraft, allowEmptyTitle: true) else { return }
        provisionalNoteIDs.remove(renamedID)
        if !titleWasChanged { provisionalNoteIDs.insert(renamedID) }
        renamingNoteID = nil
        titleDraft = notes.first(where: { $0.id == renamedID })?.title ?? titleDraft
        persistTabs()
    }

    @discardableResult
    func rename(noteID: String, to rawTitle: String, allowEmptyTitle: Bool = false) -> String? {
        guard let oldNote = notes.first(where: { $0.id == noteID }) else { return nil }
        var title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.lowercased().hasSuffix(".md") { title.removeLast(3) }
        title = title.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty, allowEmptyTitle { title = oldNote.title }
        guard !title.isEmpty else {
            message = L10n.text("note_rename_failed")
            return nil
        }

        let oldURL = URL(fileURLWithPath: oldNote.path)
        var newURL = oldURL.deletingLastPathComponent().appendingPathComponent("\(title).\(oldURL.pathExtension)")
        if newURL.standardizedFileURL.path != oldURL.standardizedFileURL.path {
            newURL = NoteNaming.availableURL(in: oldURL.deletingLastPathComponent(), baseName: title)
                .deletingPathExtension().appendingPathExtension(oldURL.pathExtension)
            do {
                try FileManager.default.moveItem(at: oldURL, to: newURL)
            } catch {
                message = L10n.text("note_rename_failed")
                return nil
            }
        }

        let relativePath: String
        if let vaultURL {
            relativePath = String(newURL.path.dropFirst(vaultURL.path.count + 1))
        } else {
            relativePath = newURL.lastPathComponent
        }
        let renamed = VaultNote(path: newURL.path, relativePath: relativePath)
        if let noteIndex = notes.firstIndex(where: { $0.id == noteID }) { notes[noteIndex] = renamed }
        if let openIndex = openNotes.firstIndex(where: { $0.id == noteID }) { openNotes[openIndex].note = renamed }
        if activeNoteID == noteID { activeNoteID = renamed.id }
        if let password = encryptionPasswords.removeValue(forKey: noteID) { encryptionPasswords[renamed.id] = password }
        if provisionalNoteIDs.remove(noteID) != nil { provisionalNoteIDs.insert(renamed.id) }
        notes.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        refreshSearchResults()
        persistTabs()
        return renamed.id
    }

    private func scanNotes() {
        guard let vaultURL,
              let enumerator = FileManager.default.enumerator(
                at: vaultURL,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
              ) else {
            notes = []
            refreshSearchResults()
            return
        }

        var found: [VaultNote] = []
        for case let url as URL in enumerator {
            guard ["md", "mdenc"].contains(url.pathExtension.lowercased()) else { continue }
            let relative = String(url.path.dropFirst(vaultURL.path.count + 1))
            found.append(VaultNote(path: url.path, relativePath: relative))
        }
        let scannedNotes = found.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        if scannedNotes != notes { notes = scannedNotes }
        refreshSearchResults()
    }

    private func startWatchingVault() {
        vaultWatcher?.cancel()
        vaultWatcher = nil
        pendingVaultRefresh?.cancel()
        guard observesExternalChanges, let vaultURL else { return }
        let descriptor = Darwin.open(vaultURL.path, O_EVTONLY)
        guard descriptor >= 0 else { return }

        let watcher = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .rename, .delete, .extend, .attrib],
            queue: .main
        )
        watcher.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.scheduleVaultRefresh()
            }
        }
        watcher.setCancelHandler { Darwin.close(descriptor) }
        vaultWatcher = watcher
        watcher.resume()
    }

    private func scheduleVaultRefresh() {
        pendingVaultRefresh?.cancel()
        pendingVaultRefresh = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            // Atomic writes performed by MiniNotas also notify the directory watcher.
            // The note list cannot have changed in that case, so skip an expensive rescan.
            guard let self,
                  Date().timeIntervalSince(self.mostRecentInternalWrite) > 1 else { return }
            self.refreshVaultContents()
        }
    }

    private func restoreVault() {
        guard let path = defaults.string(forKey: vaultKey) else { return }
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else { return }
        loadVault(url, restoreTabs: true)
    }

    private func restoreOpenTabs() {
        let paths = defaults.stringArray(forKey: tabsKey) ?? []
        openNotes = paths.compactMap { path in
            guard let note = notes.first(where: { $0.path == path }),
                  !note.isEncrypted,
                  let content = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
            return OpenNote(note: note, content: content, savedContent: content)
        }
        let savedActive = defaults.string(forKey: activeKey)
        activeNoteID = openNotes.contains(where: { $0.id == savedActive }) ? savedActive : openNotes.first?.id
        provisionalNoteIDs = Set(defaults.stringArray(forKey: provisionalKey) ?? [])
            .intersection(Set(openNotes.map(\.id)))
    }

    private func persistTabs() {
        defaults.set(openNotes.map(\.note.path), forKey: tabsKey)
        defaults.set(activeNoteID, forKey: activeKey)
        defaults.set(Array(provisionalNoteIDs), forKey: provisionalKey)
        defaults.synchronize()
    }

    private func write(_ content: String, for note: VaultNote) throws {
        mostRecentInternalWrite = Date()
        if note.isEncrypted {
            guard let password = encryptionPasswords[note.id] else { throw MeldEncryption.EncryptionError.invalidPasswordOrCorruptFile }
            try MeldEncryption.encrypt(content, password: password).write(to: URL(fileURLWithPath: note.path), options: .atomic)
        } else {
            try content.write(toFile: note.path, atomically: true, encoding: .utf8)
        }
    }
}
