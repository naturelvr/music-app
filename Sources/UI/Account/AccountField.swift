import SwiftUI
import UIKit

/// A row to type an email or a password in (0.54.0): UIKit's field, so that the caret is the drawn one and the
/// eye changes nothing that was typed.
struct AccountField: UIViewRepresentable {
    enum Kind {
        case email, password
    }

    @Binding var text: String
    let kind: Kind
    let placeholder: String
    var isHidden = false
    /// The keyboard opens with the page.
    var isFirst = false
    /// The keyboard's button goes to the next row, not on.
    var leadsToNext = false
    /// Counted up to move the caret here.
    var focus = 0
    let onReturn: () -> Void

    func makeUIView(context: Context) -> AccountTextField {
        let field = AccountTextField()
        field.delegate = context.coordinator
        field.font = .systemFont(ofSize: 17)
        field.textColor = UIColor(HomeValues.Colours.textMain)
        field.keyboardAppearance = .dark
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.autocapitalizationType = .none
        field.returnKeyType = leadsToNext ? .next : .go
        field.enablesReturnKeyAutomatically = true
        field.accessibilityLabel = placeholder
        field.attributedPlaceholder = NSAttributedString(
            string: placeholder, attributes: [.foregroundColor: UIColor(HomeValues.Colours.textMain.opacity(0.4))])
        switch kind {
        case .email:
            field.keyboardType = .emailAddress
            field.textContentType = .username
        case .password:
            // Also for a new one: with `.newPassword`, iOS lays "Use Strong Password?" over the keyboard.
            field.textContentType = .password
        }
        field.isSecureTextEntry = isHidden
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.focusWhenShown = isFirst
        context.coordinator.focus = focus
        return field
    }

    func updateUIView(_ field: AccountTextField, context: Context) {
        context.coordinator.parent = self
        if field.text != text { field.text = text }
        field.tintColor = AppAccent.uiColor
        if field.isSecureTextEntry != isHidden { field.hide(isHidden) }
        if context.coordinator.focus != focus {
            context.coordinator.focus = focus
            DispatchQueue.main.async { _ = field.becomeFirstResponder() }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: AccountField
        var focus = 0
        init(_ parent: AccountField) { self.parent = parent }

        @objc func changed(_ field: UITextField) {
            parent.text = field.text ?? ""
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            parent.onReturn()
            return false
        }
    }
}

final class AccountTextField: UITextField {
    var focusWhenShown = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard focusWhenShown, window != nil else { return }
        focusWhenShown = false
        DispatchQueue.main.async { [weak self] in _ = self?.becomeFirstResponder() }
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { keepText() }
        return became
    }

    func hide(_ hidden: Bool) {
        isSecureTextEntry = hidden
        if isFirstResponder { keepText() }
        // The caret would stand where it was with letters of another width.
        let end = endOfDocument
        selectedTextRange = textRange(from: end, to: end)
    }

    /// iOS empties a hidden field with the next letter unless the text was typed in this go.
    private func keepText() {
        guard isSecureTextEntry, let old = text, !old.isEmpty else { return }
        text = ""
        insertText(old)
    }

    override func caretRect(for position: UITextPosition) -> CGRect {
        let rect = super.caretRect(for: position)
        return CGRect(x: rect.minX, y: rect.midY - 11, width: 2, height: 22)
    }
}
