import UIKit

/// The iOS share sheet for a YouTube Music link, shown over whatever is on screen.
@MainActor
enum SharePresenter {
    private static let retryDelay: Duration = .milliseconds(50)
    /// Two seconds: far longer than a menu takes to close.
    private static let tries = 40

    static func share(_ link: String) {
        guard let url = URL(string: link) else { return }
        Task {
            // Chosen in a menu: iOS refuses to show anything while the menu is still closing.
            for _ in 0 ..< tries {
                if let top = settledTop() {
                    top.present(UIActivityViewController(activityItems: [url], applicationActivities: nil), animated: true)
                    return
                }
                try? await Task.sleep(for: retryDelay)
            }
        }
    }

    /// The front view controller; nil while a menu or a sheet is still coming or going.
    private static func settledTop() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first,
              var top = scene.keyWindow?.rootViewController else { return nil }
        while let shown = top.presentedViewController {
            let isMenu = String(describing: type(of: shown)).contains("ContextMenu")
            if isMenu || shown.isBeingDismissed || shown.isBeingPresented { return nil }
            top = shown
        }
        return top
    }
}
