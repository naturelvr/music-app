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
        guard opensKeyboard, window != nil else { return }
        asking = Task { [weak self] in
            for _ in 0 ..< Self.mostTries {
                guard let self, !Task.isCancelled, self.window != nil else { return }
                if self.isFirstResponder || self.becomeFirstResponder() { return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }
}
