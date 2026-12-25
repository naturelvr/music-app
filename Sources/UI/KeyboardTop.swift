import SwiftUI
import UIKit

extension View {
    /// Where the keyboard begins, from the screen's top; nil: it isn't open. Changes along with it.
    /// Starts with `Keyboard.top`: it may be open already. Never lower while it is open: iOS's row over the keys
    /// ("Passwords") comes and goes with every field, and the button would jump with it (0.55.0).
    func followsKeyboard(_ top: Binding<CGFloat?>) -> some View {
        onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let new = Keyboard.place(after: note) else { return }
            let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
            withAnimation(.easeOut(duration: duration)) { top.wrappedValue = Keyboard.top(new, was: top.wrappedValue) }
        }
    }
}

@MainActor
enum Keyboard {
    /// What the next page types with.
    enum Kind {
        case email, password, code, name
    }

    /// Where it begins now; nil: closed.
    private(set) static var top: CGFloat?
    static var isOpen: Bool { top != nil }

    private static var watching: (any NSObjectProtocol)?
    private static let holder = UITextField(frame: CGRect(x: -20, y: -20, width: 10, height: 10))
    private static var movesUntil: Date?

    /// Once, when Vela starts.
    static func watch() {
        guard watching == nil else { return }
        watching = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: nil) { note in
            let new = place(after: note)
            MainActor.assumeIsolated {
                if let new { top = Keyboard.top(new, was: top) }
            }
        }
    }

    nonisolated static func place(after note: Notification) -> (y: CGFloat, isOpen: Bool)? {
        guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return nil }
        return (frame.minY, frame.minY < HomeValues.canvasHeight)
    }

    static func top(_ new: (y: CGFloat, isOpen: Bool), was old: CGFloat?) -> CGFloat? {
        new.isOpen ? min(new.y, old ?? new.y) : nil
    }

    /// It would stay over the next page.
    static func close() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    // MARK: From page to page

    /// The next page has a field, too (0.55.0). iOS closes the keyboard along with the page it belongs to, and the
    /// next page could only open it again when it has come in. So a field outside the pages has it meanwhile.
    /// `pageMoves`: until `pageArrived`.
    static func hold(_ kind: Kind, pageMoves: Bool) {
        guard isOpen, let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        // The keys of the field it is kept for. Without its kind of text: iOS's row over the keys then comes once,
        // for the field itself, and not for this one, too.
        holder.text = ""
        holder.keyboardAppearance = .dark
        holder.autocorrectionType = .no
        holder.spellCheckingType = .no
        holder.autocapitalizationType = kind == .name ? .words : .none
        holder.enablesReturnKeyAutomatically = true
        holder.isSecureTextEntry = kind == .password
        switch kind {
        case .email: (holder.keyboardType, holder.returnKeyType) = (.emailAddress, .next)
        case .password: (holder.keyboardType, holder.returnKeyType) = (.default, .go)
        case .code: (holder.keyboardType, holder.returnKeyType) = (.numberPad, .default)
        case .name: (holder.keyboardType, holder.returnKeyType) = (.default, .done)
        }
        holder.accessibilityElementsHidden = true
        if holder.window !== window { window.addSubview(holder) }
        guard holder.becomeFirstResponder() else { return }
        movesUntil = pageMoves ? Date().addingTimeInterval(3) : nil
    }

    static func pageArrived() { movesUntil = nil }

    /// The field of a page that is still on its way waits.
    static var mustWait: Bool { holder.isFirstResponder && movesUntil.map { $0 > Date() } == true }

    /// What was typed while nobody else had it, for the field that takes over.
    static func takeTyped() -> String {
        guard holder.isFirstResponder, let text = holder.text, !text.isEmpty else { return "" }
        holder.text = ""
        return text
    }
}
