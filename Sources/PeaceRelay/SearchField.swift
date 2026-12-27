import AppKit
import SwiftUI

/// AppKit handles the macOS focus ring, field editor, text selection, search
/// cancel button and IME. SwiftUI owns the search text and filtering.
struct SearchField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let focusRequest: Int

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.controlSize = .large
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        field.sendsWholeSearchString = false
        field.sendsSearchStringImmediately = true
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.changed(_:))
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        let coordinator = context.coordinator
        let focus = coordinator.parent.focusRequest != focusRequest
        coordinator.parent = self
        if field.placeholderString != placeholder {
            field.placeholderString = placeholder
            field.setAccessibilityLabel(placeholder)
            field.toolTip = placeholder + "  ⌘F"
        }
        let composing = (field.currentEditor() as? NSTextView)?.hasMarkedText() == true
        if !composing && field.stringValue != text { field.stringValue = text }
        if focus { field.window?.makeFirstResponder(field); field.selectText(nil) }
    }

    @MainActor final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: SearchField
        init(_ parent: SearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSearchField { changed(field) }
        }

        @objc func changed(_ field: NSSearchField) {
            if (field.currentEditor() as? NSTextView)?.hasMarkedText() == true { return }
            if parent.text != field.stringValue { parent.text = field.stringValue }
        }
    }
}
