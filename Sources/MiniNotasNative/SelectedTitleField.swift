import AppKit
import SwiftUI

struct SelectedTitleField: NSViewRepresentable {
    @Binding var text: String
    let fontSize: Double
    let onCommit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: fontSize, weight: .bold)
        (field.cell as? NSTextFieldCell)?.sendsActionOnEndEditing = false
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.commit)
        context.coordinator.scheduleFocusAndSelection(for: field)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        field.font = .systemFont(ofSize: fontSize, weight: .bold)
        if field.stringValue != text { field.stringValue = text }
        context.coordinator.scheduleFocusAndSelection(for: field)
    }

    @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SelectedTitleField
        private var committed = false
        private var didSelectInitialTitle = false
        private var selectionScheduled = false

        init(_ parent: SelectedTitleField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func scheduleFocusAndSelection(for field: NSTextField) {
            guard !didSelectInitialTitle, !selectionScheduled else { return }
            selectionScheduled = true
            attemptFocusAndSelection(for: field, attemptsRemaining: 8)
        }

        private func attemptFocusAndSelection(for field: NSTextField, attemptsRemaining: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self, weak field] in
                guard let self, let field, !self.didSelectInitialTitle else { return }
                self.selectionScheduled = false
                guard let window = field.window else {
                    if attemptsRemaining > 1 {
                        self.selectionScheduled = true
                        self.attemptFocusAndSelection(for: field, attemptsRemaining: attemptsRemaining - 1)
                    }
                    return
                }
                window.makeFirstResponder(field)
                field.selectText(nil)
                if let editor = field.currentEditor() as? NSTextView {
                    editor.setSelectedRange(NSRange(location: 0, length: (field.stringValue as NSString).length))
                    self.didSelectInitialTitle = editor.selectedRange().length == (field.stringValue as NSString).length
                }
                if !self.didSelectInitialTitle, attemptsRemaining > 1 {
                    self.selectionScheduled = true
                    self.attemptFocusAndSelection(for: field, attemptsRemaining: attemptsRemaining - 1)
                }
            }
        }

        @objc func commit() {
            guard !committed else { return }
            committed = true
            parent.onCommit()
        }
    }
}
