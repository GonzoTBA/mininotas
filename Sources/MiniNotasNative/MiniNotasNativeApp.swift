import SwiftUI

@main
struct MiniNotasNativeApp: App {
    @StateObject private var store = VaultStore()
    @State private var automaticColorScheme = Self.colorSchemeForCurrentTime()
    private let appearanceTimer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(automaticColorScheme)
                .background(WindowTitleConfigurator())
                .onReceive(appearanceTimer) { _ in
                    automaticColorScheme = Self.colorSchemeForCurrentTime()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    store.persistSession()
                }
        }
        .defaultSize(width: 1180, height: 760)
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(L10n.text("about")) { NSApplication.shared.orderFrontStandardAboutPanel(nil) }
            }
            CommandGroup(after: .textEditing) {
                Button(L10n.text("focus_search")) {
                    NotificationCenter.default.post(name: .focusSearch, object: nil)
                }
                .keyboardShortcut("f", modifiers: .command)
            }
            CommandGroup(after: .newItem) {
                Button(L10n.text("new_note")) { store.createNote() }
                    .keyboardShortcut("t", modifiers: .command)
                    .disabled(store.vaultURL == nil)
                Button(L10n.text("create_linked_note")) {
                    NotificationCenter.default.post(name: .createLinkedNote, object: nil)
                }
                .keyboardShortcut("t", modifiers: [.command, .option])
                .disabled(store.activeNote == nil)
            }
            CommandGroup(after: .saveItem) {
                Button(L10n.text("save_note")) { store.saveActive() }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(store.activeNote == nil)
                Button(L10n.text("print_note")) {
                    guard let note = store.activeNote else { return }
                    NotePrintService.print(note: note)
                }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(store.activeNote == nil)
                Button(L10n.text("export_pdf")) {
                    guard let note = store.activeNote else { return }
                    NotePrintService.exportPDF(note: note)
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(store.activeNote == nil)
            }
        }

        Settings {
            SettingsView()
        }
    }

    private static func colorSchemeForCurrentTime(_ date: Date = Date()) -> ColorScheme {
        let hour = Calendar.autoupdatingCurrent.component(.hour, from: date)
        return hour >= 20 || hour < 7 ? .dark : .light
    }
}

private struct WindowTitleConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            view.window?.title = "MiniNotas"
            view.window?.titleVisibility = .hidden
            view.window?.titlebarAppearsTransparent = false
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
