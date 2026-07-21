import AppKit

@MainActor
enum NoteRenamePrompt {
    static func present(currentTitle: String, completion: @escaping (String?) -> Void) {
        let alert = NSAlert()
        alert.messageText = L10n.text("rename_note")
        alert.addButton(withTitle: L10n.text("rename_note"))
        alert.addButton(withTitle: L10n.text("cancel"))

        let field = NSTextField(string: currentTitle)
        field.placeholderString = L10n.text("note_title")
        field.frame = NSRect(x: 0, y: 0, width: 320, height: 24)
        alert.accessoryView = field

        let finish: (NSApplication.ModalResponse) -> Void = { response in
            completion(response == .alertFirstButtonReturn ? field.stringValue : nil)
        }

        if let window = NSApp.keyWindow {
            alert.beginSheetModal(for: window, completionHandler: finish)
            DispatchQueue.main.async {
                window.makeFirstResponder(field)
                field.selectText(nil)
            }
        } else {
            finish(alert.runModal())
        }
    }
}
