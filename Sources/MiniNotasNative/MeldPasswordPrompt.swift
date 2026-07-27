import AppKit

@MainActor
enum MeldPasswordPrompt {
    static func unlock(noteTitle: String, completion: @escaping (String?) -> Void) {
        present(title: "Desbloquear \(noteTitle)", confirmation: false, completion: completion)
    }

    static func encrypt(noteTitle: String, completion: @escaping (String?) -> Void) {
        present(title: "Cifrar y reemplazar \(noteTitle)", confirmation: true, completion: completion)
    }

    private static func present(title: String, confirmation: Bool, completion: @escaping (String?) -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = confirmation
            ? "La nota sin cifrar se sustituirá por un archivo .mdenc. La contraseña no se guarda."
            : "Introduce la contraseña. Sólo se conservará en memoria mientras la pestaña permanezca abierta."
        alert.addButton(withTitle: confirmation ? "Cifrar" : "Desbloquear")
        alert.addButton(withTitle: L10n.text("cancel"))

        let password = NSSecureTextField()
        password.placeholderString = "Contraseña"
        password.frame = NSRect(x: 0, y: 28, width: 340, height: 24)
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: confirmation ? 52 : 24))
        accessory.addSubview(password)
        var confirmationField: NSSecureTextField?
        if confirmation {
            let field = NSSecureTextField()
            field.placeholderString = "Repite la contraseña"
            field.frame = NSRect(x: 0, y: 0, width: 340, height: 24)
            accessory.addSubview(field)
            confirmationField = field
        } else {
            password.frame.origin.y = 0
        }
        alert.accessoryView = accessory

        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .alertFirstButtonReturn else { return completion(nil) }
            guard !password.stringValue.isEmpty,
                  confirmationField.map({ $0.stringValue == password.stringValue }) ?? true else {
                return completion(nil)
            }
            completion(password.stringValue)
        }
        if let window = NSApp.keyWindow {
            alert.beginSheetModal(for: window, completionHandler: finish)
            DispatchQueue.main.async { window.makeFirstResponder(password) }
        } else {
            finish(alert.runModal())
        }
    }
}
