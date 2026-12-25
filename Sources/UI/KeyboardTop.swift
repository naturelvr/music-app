import SwiftUI
import UIKit

extension View {
    /// Where the keyboard begins, from the screen's top; nil: it isn't open. Changes along with it.
    func followsKeyboard(_ top: Binding<CGFloat?>) -> some View {
        onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
            withAnimation(.easeOut(duration: duration)) {
                top.wrappedValue = frame.minY < HomeValues.canvasHeight ? frame.minY : nil
            }
        }
    }
}

enum Keyboard {
    /// It would stay over the next page.
    @MainActor
    static func close() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
