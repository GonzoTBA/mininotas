import AppKit
import SwiftUI

enum KeyRouting {
    static func shouldPassThroughToTextInput(
        searchOrResultsFocused: Bool,
        firstResponderIsFieldEditor: Bool
    ) -> Bool {
        searchOrResultsFocused || firstResponderIsFieldEditor
    }
}

enum SearchTabDestination: Equatable {
    case editor
    case results
    case unchanged
}

enum SearchFocusRouting {
    static func tabDestination(query: String, hasResults: Bool) -> SearchTabDestination {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .editor }
        return hasResults ? .results : .unchanged
    }
}

struct KeyEventMonitor: NSViewRepresentable {
    let handler: (NSEvent) -> Bool

    final class Coordinator {
        var monitor: Any?
        var handler: (NSEvent) -> Bool

        init(handler: @escaping (NSEvent) -> Bool) {
            self.handler = handler
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(handler: handler)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            context.coordinator.handler(event) ? nil : event
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.handler = handler
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor {
            NSEvent.removeMonitor(monitor)
            coordinator.monitor = nil
        }
    }
}
