import Accessibility
import Observation
import SwiftUI

/// The app's one toast (0.25.0; before, each page had its own): RootView shows it over every page,
/// so a menu can report what it did wherever it was opened.
@MainActor
@Observable
final class Toaster {
    private(set) var text: String?
    @ObservationIgnored private var hiding: Task<Void, Never>?

    /// Shown for 1.8 s; a newer one replaces it.
    func show(_ value: String) {
        text = value
        AccessibilityNotification.Announcement(value).post()
        hiding?.cancel()
        hiding = Task {
            try? await Task.sleep(for: ArtistValues.Toast.duration)
            guard !Task.isCancelled else { return }
            text = nil
        }
    }
}

/// A view of its own, so a toast redraws only this.
struct ToastOverlay: View {
    let toaster: Toaster

    var body: some View {
        PageToast(text: toaster.text)
    }
}
