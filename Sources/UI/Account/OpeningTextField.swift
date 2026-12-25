import UIKit

/// Opens the keyboard with its page (0.54.0). A page that comes in is put elsewhere on the way, which closes a
/// keyboard that just opened, so it is asked for again then. Not while the page goes: the next one has a field, too.
/// 0.55.0: from a page with a keyboard it stays open (`Keyboard.hold`), and this field takes it over.
class OpeningTextField: UITextField {
    var opensKeyboard = false
    /// Not when its page is seen again.
    var opensOnce = false
    private var shown: Date?
    private var gone: Date?
    private var asking: Task<Void, Never>?

    private static let mostTries = 80

    override func didMoveToWindow() {
        super.didMoveToWindow()
        asking?.cancel()
        QueueTest.log("keyboard \(accessibilityLabel ?? "?") window \(window != nil), first \(isFirstResponder)")
        guard window != nil else {
            gone = Date()
            return
        }
        guard opensKeyboard else { return }
        let isOnlyMoved = gone.map { Date().timeIntervalSince($0) < 0.3 } ?? false
        if !isOnlyMoved {
            if opensOnce, shown != nil { return }
            shown = Date()
        }
        guard let shown, Date().timeIntervalSince(shown) < 3 else { return }
        asking = Task { [weak self] in
            for _ in 0 ..< Self.mostTries {
                guard let self, !Task.isCancelled, self.window != nil else { return }
                if !Keyboard.mustWait, self.isFirstResponder || self.takeKeyboard() { return }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private func takeKeyboard() -> Bool {
        let typed = Keyboard.takeTyped()
        guard becomeFirstResponder() else { return false }
        if !typed.isEmpty { insertText(typed) }
        return true
    }
}
