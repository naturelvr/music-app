import UIKit

/// Opens the keyboard with its page (0.54.0). iOS can refuse that while the page is still coming in, above all the
/// first time after an install, so it is asked again until it says yes.
class OpeningTextField: UITextField {
    var opensKeyboard = false
    private var asking: Task<Void, Never>?

    private static let mostTries = 40

    override func didMoveToWindow() {
        super.didMoveToWindow()
        asking?.cancel()
        QueueTest.log("keyboard \(accessibilityLabel ?? "?") window \(window != nil), first \(isFirstResponder)")
        guard opensKeyboard, window != nil else { return }
        asking = Task { [weak self] in
            for n in 0 ..< Self.mostTries {
                guard let self, !Task.isCancelled, self.window != nil else { return }
                let became = self.isFirstResponder || self.becomeFirstResponder()
                QueueTest.log("keyboard \(self.accessibilityLabel ?? "?") try \(n): \(became), key window \(self.window?.isKeyWindow == true), app \(UIApplication.shared.applicationState.rawValue)")
                if became { return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }
}
