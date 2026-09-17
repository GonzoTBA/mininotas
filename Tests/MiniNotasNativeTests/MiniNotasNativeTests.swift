import XCTest
@testable import MiniNotasNative

final class MiniNotasNativeTests: XCTestCase {
    func testMeldEncryptionRoundTripAndEnvelope() throws {
        let encrypted = try MeldEncryption.encrypt("contenido secreto", password: "contraseña segura")
        let object = try JSONSerialization.jsonObject(with: encrypted) as? [String: Any]
        XCTAssertEqual(object?["version"] as? String, "2.0")
        XCTAssertEqual(object?["hint"] as? String, "")
        XCTAssertNotNil(object?["encodedData"] as? String)
        XCTAssertEqual(try MeldEncryption.decrypt(encrypted, password: "contraseña segura"), "contenido secreto")
        XCTAssertThrowsError(try MeldEncryption.decrypt(encrypted, password: "otra contraseña"))
    }
    func testMarkdownDividerSyntax() {
        XCTAssertTrue(MarkdownSyntax.isDivider("---"))
        XCTAssertTrue(MarkdownSyntax.isDivider("  ***  "))
        XCTAssertFalse(MarkdownSyntax.isDivider("--"))
    }

    func testMarkdownLinkDestination() {
        XCTAssertEqual(MarkdownLinkSyntax.destination(in: "[OpenAI](https://openai.com/docs)")?.absoluteString, "https://openai.com/docs")
        XCTAssertNil(MarkdownLinkSyntax.destination(in: "[sin enlace]"))
    }

    func testClipboardReturnsSelectedPlainText() {
        XCTAssertEqual(ClipboardEditing.selectedPlainText(in: "uno dos", range: NSRange(location: 4, length: 3)), "dos")
        XCTAssertNil(ClipboardEditing.selectedPlainText(in: "uno", range: NSRange(location: 0, length: 0)))
    }

    func testCalendarAdvancesOnlyWhenFollowingToday() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let yesterday = Date(timeIntervalSince1970: 1_784_630_400)
        let today = Date(timeIntervalSince1970: 1_784_716_800)
        XCTAssertTrue(CalendarDayTracking.shouldAdvanceSelectedDate(
            selectedDate: yesterday, observedDay: yesterday, currentDate: today, calendar: calendar
        ))
        XCTAssertFalse(CalendarDayTracking.shouldAdvanceSelectedDate(
            selectedDate: Date(timeIntervalSince1970: 1_784_544_000), observedDay: yesterday, currentDate: today, calendar: calendar
        ))
    }

    @MainActor
    func testRefreshingVaultContentsFindsNewExternalNote() throws {
        let suiteName = "MiniNotasVaultRefreshTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let vault = FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniNotasVaultRefresh-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: vault) }

        let store = VaultStore(defaults: defaults)
        store.loadVault(vault, restoreTabs: false)
        try "Nueva nota externa".write(to: vault.appendingPathComponent("Externa.md"), atomically: true, encoding: .utf8)
        store.refreshVaultContents()

        XCTAssertEqual(store.notes.map(\.title), ["Externa"])
    }

    @MainActor
    func testMovingOpenTabPlacesItBeforeItsDropTarget() throws {
        let suiteName = "MiniNotasTabOrderTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let vault = FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniNotasTabOrder-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: vault) }
        for title in ["Uno", "Dos", "Tres"] {
            try "".write(to: vault.appendingPathComponent("\(title).md"), atomically: true, encoding: .utf8)
        }

        let store = VaultStore(defaults: defaults)
        store.loadVault(vault, restoreTabs: false)
        store.notes.forEach(store.open)
        let initialOrder = store.openNotes.map(\.note.title)
        let first = try XCTUnwrap(store.openNotes.first?.id)
        let last = try XCTUnwrap(store.openNotes.last?.id)
        store.moveTab(last, before: first)

        XCTAssertEqual(store.openNotes.map(\.note.title), [initialOrder.last!] + Array(initialOrder.dropLast()))
    }

    @MainActor
    func testDeepSearchFindsBodyTextAndShowsContext() throws {
        let suiteName = "MiniNotasDeepSearchTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let vault = FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniNotasDeepSearch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: vault) }
        try "Primera línea\nEl zorro azul descansa aquí.".write(
            to: vault.appendingPathComponent("Idea.md"), atomically: true, encoding: .utf8
        )

        let store = VaultStore(defaults: defaults)
        store.loadVault(vault, restoreTabs: false)
        store.query = "zorro"
        XCTAssertTrue(store.searchResults.isEmpty)

        store.searchInContent = true
        XCTAssertEqual(store.searchResults.map(\.note.title), ["Idea"])
        XCTAssertEqual(store.searchResults.first?.snippet, "El zorro azul descansa aquí.")
    }

    @MainActor
    func testDeepSearchCombinesTermsFromTitleAndDifferentBodyLines() throws {
        let suiteName = "MiniNotasDistributedSearchTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let vault = FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniNotasDistributedSearch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: vault) }
        try "Cuenta en UDMedia\nDatos de acceso del servicio".write(
            to: vault.appendingPathComponent("Hosting Happy Chip.md"), atomically: true, encoding: .utf8
        )

        let store = VaultStore(defaults: defaults)
        store.loadVault(vault, restoreTabs: false)
        store.searchInContent = true
        store.query = "udmedia happy chip"

        XCTAssertEqual(store.searchResults.map(\.note.title), ["Hosting Happy Chip"])
        XCTAssertEqual(store.searchResults.first?.snippet, "Cuenta en UDMedia")
    }

    func testCommandCCopiesOnlyWhenTextIsSelected() {
        XCTAssertTrue(CopyEditing.hasCopyableSelection(NSRange(location: 4, length: 8)))
        XCTAssertFalse(CopyEditing.hasCopyableSelection(NSRange(location: 4, length: 0)))
    }

    func testTabFromEmptySearchMovesToEditor() {
        XCTAssertEqual(SearchFocusRouting.tabDestination(query: "", hasResults: false), .editor)
        XCTAssertEqual(SearchFocusRouting.tabDestination(query: "   ", hasResults: false), .editor)
    }

    func testTabFromSearchMovesToResultsWhenAvailable() {
        XCTAssertEqual(SearchFocusRouting.tabDestination(query: "nota", hasResults: true), .results)
        XCTAssertEqual(SearchFocusRouting.tabDestination(query: "nota", hasResults: false), .unchanged)
    }

    func testNewNoteUsesNextAvailableUntitledName() throws {
        let vault = FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniNotasNaming-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: vault) }
        try "".write(to: vault.appendingPathComponent("Sin título.md"), atomically: true, encoding: .utf8)
        try "".write(to: vault.appendingPathComponent("Sin título 2.md"), atomically: true, encoding: .utf8)

        XCTAssertEqual(
            NoteNaming.availableURL(in: vault, baseName: "Sin título").lastPathComponent,
            "Sin título 3.md"
        )
    }

    @MainActor
    func testCreateNoteOpensNewTabAndSelectsIt() throws {
        let suiteName = "MiniNotasCreateNoteTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let vault = FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniNotasCreate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: vault) }

        let store = VaultStore(defaults: defaults)
        store.loadVault(vault, restoreTabs: false)
        store.createNote()

        XCTAssertEqual(store.openNotes.count, 1)
        XCTAssertEqual(store.activeNoteID, store.openNotes.first?.id)
        XCTAssertEqual(store.mode, .insert)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(store.activeNote?.note.path)))
    }

    @MainActor
    func testReplacingDefaultTitleRenamesFileAndActiveTab() throws {
        let suiteName = "MiniNotasRenameTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let vault = FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniNotasRename-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: vault) }

        let store = VaultStore(defaults: defaults)
        store.loadVault(vault, restoreTabs: false)
        store.createNote()
        let provisionalPath = try XCTUnwrap(store.activeNote?.note.path)
        store.titleDraft = "Proyecto nuevo"
        store.commitNewNoteTitle(noteID: try XCTUnwrap(store.activeNoteID))

        XCTAssertFalse(FileManager.default.fileExists(atPath: provisionalPath))
        XCTAssertEqual(store.activeNote?.note.title, "Proyecto nuevo")
        XCTAssertEqual(store.openNotes.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(store.activeNote?.note.path)))
    }

    @MainActor
    func testRenameExistingNotePreservesContentAndOpenTab() throws {
        let suiteName = "MiniNotasExistingRenameTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let vault = FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniNotasExistingRename-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: vault) }
        try "contenido importante".write(to: vault.appendingPathComponent("Antes.md"), atomically: true, encoding: .utf8)

        let store = VaultStore(defaults: defaults)
        store.loadVault(vault, restoreTabs: false)
        let note = try XCTUnwrap(store.notes.first)
        store.open(note)
        let renamedID = try XCTUnwrap(store.rename(noteID: note.id, to: "Después"))

        XCTAssertEqual(store.activeNoteID, renamedID)
        XCTAssertEqual(store.activeNote?.note.title, "Después")
        XCTAssertEqual(store.activeNote?.content, "contenido importante")
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Después.md").path))
    }

    @MainActor
    func testClosingEmptyUntitledNoteDeletesIt() throws {
        let suiteName = "MiniNotasDiscardTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let vault = FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniNotasDiscard-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: vault) }

        let store = VaultStore(defaults: defaults)
        store.loadVault(vault, restoreTabs: false)
        store.createNote()
        let noteID = try XCTUnwrap(store.activeNoteID)
        let path = try XCTUnwrap(store.activeNote?.note.path)
        store.close(noteID)

        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
        XCTAssertTrue(store.openNotes.isEmpty)
        XCTAssertTrue(store.notes.isEmpty)
    }

    @MainActor
    func testDeletingOpenNoteRemovesFileTabAndSelectsRemainingTab() throws {
        let suiteName = "MiniNotasDeleteTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let vault = FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniNotasDelete-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: vault) }
        try "uno".write(to: vault.appendingPathComponent("Uno.md"), atomically: true, encoding: .utf8)
        try "dos".write(to: vault.appendingPathComponent("Dos.md"), atomically: true, encoding: .utf8)

        let store = VaultStore(defaults: defaults)
        store.loadVault(vault, restoreTabs: false)
        let one = try XCTUnwrap(store.notes.first(where: { $0.title == "Uno" }))
        let two = try XCTUnwrap(store.notes.first(where: { $0.title == "Dos" }))
        store.open(one)
        store.open(two)
        store.delete(two, moveToTrash: false)

        XCTAssertFalse(FileManager.default.fileExists(atPath: two.path))
        XCTAssertEqual(store.openNotes.map(\.note.title), ["Uno"])
        XCTAssertEqual(store.activeNote?.note.title, "Uno")
        XCTAssertFalse(store.notes.contains(two))
    }

    func testSearchFieldKeystrokesBypassVimRouting() {
        XCTAssertTrue(KeyRouting.shouldPassThroughToTextInput(
            searchOrResultsFocused: true,
            firstResponderIsFieldEditor: false
        ))
        XCTAssertTrue(KeyRouting.shouldPassThroughToTextInput(
            searchOrResultsFocused: false,
            firstResponderIsFieldEditor: true
        ))
        XCTAssertFalse(KeyRouting.shouldPassThroughToTextInput(
            searchOrResultsFocused: false,
            firstResponderIsFieldEditor: false
        ))
    }

    @MainActor
    func testOpenTabsAndActiveNoteSurviveRelaunch() throws {
        let suiteName = "MiniNotasNativeTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return XCTFail("No se pudo crear UserDefaults aislado")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let vault = FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniNotasVault-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: vault) }
        try "primera".write(to: vault.appendingPathComponent("Primera.md"), atomically: true, encoding: .utf8)
        try "ultima".write(to: vault.appendingPathComponent("Ultima.md"), atomically: true, encoding: .utf8)

        let firstLaunch = VaultStore(defaults: defaults)
        firstLaunch.loadVault(vault, restoreTabs: false)
        let firstNote = try XCTUnwrap(firstLaunch.notes.first(where: { $0.title == "Primera" }))
        let lastNote = try XCTUnwrap(firstLaunch.notes.first(where: { $0.title == "Ultima" }))
        firstLaunch.open(firstNote)
        firstLaunch.open(lastNote)
        firstLaunch.persistSession()

        let relaunched = VaultStore(defaults: defaults)
        XCTAssertEqual(relaunched.openNotes.map(\.note.title), ["Primera", "Ultima"])
        XCTAssertEqual(relaunched.activeNote?.note.title, "Ultima")
    }

    func testGermanDateDisplay() {
        XCTAssertEqual(GermanDate.displayTitle(for: "2026-07-16"), "16.07.2026")
    }

    func testNonDateTitleIsUnchanged() {
        XCTAssertEqual(GermanDate.displayTitle(for: "Gedanken"), "Gedanken")
    }

    func testDailyFilenameUsesISOForObsidian() {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = .current
        components.year = 2026
        components.month = 7
        components.day = 16
        XCTAssertEqual(GermanDate.filename(for: components.date!), "2026-07-16.md")
    }

    func testMarkdownCreatesStructuredBlocks() {
        let document = MarkdownDocument("# Titel\n\nAbsatz mit **fett**.\n\n- Eins\n  - Zwei\n\n---\n\n> Zitat\n\n```\ncode\n```")
        XCTAssertEqual(document.blocks.count, 6)
        guard case let .heading(level, text) = document.blocks[0].kind else {
            return XCTFail("Erster Block sollte eine Überschrift sein")
        }
        XCTAssertEqual(level, 1)
        XCTAssertEqual(text, "Titel")
        guard case let .unorderedList(items) = document.blocks[2].kind else {
            return XCTFail("Dritter Block sollte eine Liste sein")
        }
        XCTAssertEqual(items.map(\.depth), [0, 1])
        guard case .divider = document.blocks[3].kind else {
            return XCTFail("Vierter Block sollte eine Trennlinie sein")
        }
    }

    func testVimDDSelectsTheWholeCurrentLine() {
        let text = "uno\ndos\ntres"
        let range = VimEditing.lineRange(in: text, cursor: 5)
        XCTAssertEqual((text as NSString).substring(with: range), "dos\n")
    }

    func testVimDDSelectsLastLineWithoutTrailingNewline() {
        let text = "uno\ndos"
        let range = VimEditing.lineRange(in: text, cursor: 6)
        XCTAssertEqual((text as NSString).substring(with: range), "dos")
    }

    func testVimDDWithCountSelectsMultipleLines() {
        let text = "uno\ndos\ntres\ncuatro"
        let range = VimEditing.lineRange(in: text, cursor: 5, count: 2)
        XCTAssertEqual((text as NSString).substring(with: range), "dos\ntres\n")
    }

    func testVimReplaceCountDoesNotCrossLineBoundary() {
        let range = VimEditing.replacementRange(in: "abc\ndef", cursor: 1, count: 5)
        XCTAssertEqual(range, NSRange(location: 1, length: 2))
    }

    func testVimReplaceAtEndOfFileDoesNothing() {
        XCTAssertNil(VimEditing.replacementRange(in: "abc", cursor: 3, count: 1))
    }

    func testVimAppendMovesAfterCharacterWithoutCrossingLine() {
        XCTAssertEqual(VimEditing.appendPosition(in: "abc\n", cursor: 1), 2)
        XCTAssertEqual(VimEditing.appendPosition(in: "abc\n", cursor: 2), 3)
        XCTAssertEqual(VimEditing.appendPosition(in: "abc\n", cursor: 3), 3)
        XCTAssertEqual(VimEditing.appendPosition(in: "", cursor: 0), 0)
    }

    func testVimChangeWordSelectsFromCursorToWordEnd() {
        let text = "hola mundo"
        let range = VimEditing.changeWordRange(in: text, cursor: 1)
        XCTAssertEqual(range, NSRange(location: 1, length: 3))
        XCTAssertEqual((text as NSString).substring(with: try! XCTUnwrap(range)), "ola")
    }

    func testVimChangeWordCountIncludesFollowingWords() {
        let text = "uno dos tres"
        let range = VimEditing.changeWordRange(in: text, cursor: 0, count: 2)
        XCTAssertEqual((text as NSString).substring(with: try! XCTUnwrap(range)), "uno dos")
    }

    func testBulletContinuationPreservesIndentation() {
        XCTAssertEqual(MarkdownListEditing.bulletPrefix(in: "    - Elemento"), "    - ")
        XCTAssertEqual(MarkdownListEditing.bulletPrefix(in: "* Elemento"), "* ")
    }

    func testOrderedListContinuationIncrementsAndPreservesIndentation() {
        XCTAssertEqual(MarkdownListEditing.orderedPrefix(in: "  12. Elemento"), "  12. ")
        XCTAssertEqual(MarkdownListEditing.continuationPrefix(in: "  12. Elemento"), "  13. ")
        XCTAssertTrue(MarkdownListEditing.isEmptyListItem("  12. "))
    }

    func testNestedOrderedListUsesHierarchicalNumbers() {
        XCTAssertEqual(MarkdownListEditing.nestedOrderedPrefix(in: "1. Elemento"), "  1.1. ")
        XCTAssertEqual(MarkdownListEditing.continuationPrefix(in: "  1.1. Elemento"), "  1.2. ")
        XCTAssertEqual(MarkdownListEditing.outdentedOrderedPrefix(in: "  1.2. Elemento"), "1. ")
    }

    func testEmptyBulletEndsList() {
        XCTAssertTrue(MarkdownListEditing.isEmptyBullet("  - "))
        XCTAssertFalse(MarkdownListEditing.isEmptyBullet("  - Texto"))
    }

    func testChecklistCreationPreservesContentAndIndentation() {
        XCTAssertEqual(MarkdownListEditing.checklistLine(from: ""), "- [ ] ")
        XCTAssertEqual(MarkdownListEditing.checklistLine(from: "Comprar pan"), "- [ ] Comprar pan")
        XCTAssertEqual(MarkdownListEditing.checklistLine(from: "  - Comprar pan"), "  - [ ] Comprar pan")
        XCTAssertEqual(MarkdownListEditing.checklistLine(from: "  1. Comprar pan"), "  - [ ] Comprar pan")
    }

    func testChecklistContinuationCreatesAnotherUncheckedItem() {
        XCTAssertEqual(MarkdownListEditing.checklistPrefix(in: "  - [x] Hecho"), "  - [x] ")
        XCTAssertEqual(MarkdownListEditing.continuationPrefix(in: "  - [x] Hecho"), "  - [ ] ")
        XCTAssertTrue(MarkdownListEditing.isEmptyListItem("  - [ ] "))
    }

    func testChecklistToggleChangesOnlyItsStateMarker() {
        XCTAssertEqual(
            MarkdownListEditing.toggledChecklist(in: "- [ ] Comprar pan", cursor: 5),
            "- [x] Comprar pan"
        )
        XCTAssertEqual(
            MarkdownListEditing.toggledChecklist(in: "- [x] Comprar pan", cursor: 5),
            "- [ ] Comprar pan"
        )
    }

    func testChecklistCompletionIsRecognisedForRendering() {
        XCTAssertTrue(MarkdownListEditing.isChecklistCompleted("- [x] Terminado"))
        XCTAssertTrue(MarkdownListEditing.isChecklistCompleted("  - [X] Terminado"))
        XCTAssertFalse(MarkdownListEditing.isChecklistCompleted("- [ ] Pendiente"))
    }

    func testListItemDragReordersAnItemTogetherWithItsChildren() {
        let text = "- Primero\n- Segundo\n  - Hijo\n- Tercero\n"
        let first = MarkdownListEditing.itemRange(in: text, cursor: 0)!
        let second = MarkdownListEditing.itemRange(in: text, cursor: 10)!

        XCTAssertEqual(
            MarkdownListEditing.reorderedText(in: text, sourceRange: first, targetRange: second, placeAfterTarget: true),
            "- Segundo\n  - Hijo\n- Primero\n- Tercero\n"
        )
    }

    func testListItemDragOnlyAllowsSiblingItems() {
        let text = "- Primero\n  - Hijo\n- Segundo\n"
        let parent = MarkdownListEditing.itemRange(in: text, cursor: 0)!
        let child = MarkdownListEditing.itemRange(in: text, cursor: 12)!
        XCTAssertFalse(MarkdownListEditing.canReorderItem(in: text, sourceRange: parent, before: child))
    }

    func testListItemDragFindsLastSiblingBelowTheList() {
        let text = "- Primero\n- Segundo\n- Tercero\n\nPárrafo posterior"
        let first = MarkdownListEditing.itemRange(in: text, cursor: 0)!
        let target = MarkdownListEditing.previousSiblingItemRange(
            in: text,
            sourceRange: first,
            before: (text as NSString).length
        )
        XCTAssertEqual((text as NSString).substring(with: target!), "- Tercero\n\n")
    }

    func testPDFExportUsesASafeFilename() {
        XCTAssertEqual(NotePrintService.defaultPDFName(for: "Lista: verano/2026"), "Lista- verano-2026.pdf")
    }

    func testNoteSearchMatchesWordsInAnyOrder() {
        XCTAssertTrue(NoteSearchMatching.matches(query: "udmedia immobilienverbund", in: "Immobilienverbund Mudanza IONOS - UDMedia"))
        XCTAssertTrue(NoteSearchMatching.matches(query: "telefonia immobilienverbund", in: "Telefonía Gerd-Immobilienverbund"))
        XCTAssertFalse(NoteSearchMatching.matches(query: "udmedia inexistente", in: "Immobilienverbund Mudanza IONOS - UDMedia"))
    }

    func testCreatingInternalLinkReplacesTheCurrentSelection() {
        XCTAssertEqual(
            InternalLinkEditing.insertingLink(to: "Proyecto nuevo", in: "Antes después", replacing: NSRange(location: 6, length: 0)),
            "Antes [[Proyecto nuevo]]después"
        )
    }

    func testInternalLinkExtractsDestinationAndBuildsURL() {
        XCTAssertEqual(InternalLinkEditing.destination(in: "[[Proyecto nuevo]]"), "Proyecto nuevo")
        XCTAssertEqual(InternalLinkEditing.destination(in: "[[Proyecto nuevo|Alias]]"), "Proyecto nuevo")
        XCTAssertEqual(InternalLinkEditing.url(for: "Proyecto nuevo")?.scheme, "mininotas")
        XCTAssertEqual(InternalLinkEditing.destination(from: InternalLinkEditing.url(for: "Proyecto nuevo")!), "Proyecto nuevo")
    }

}
