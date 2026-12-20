import UIKit

/// 0.20.0: the iOS share sheet for a YouTube Music link (page menus' Share), shown over whatever is
/// on screen.
@MainActor
enum SharePresenter {
    static func share(_ link: String) {
        guard let url = URL(string: link),
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                  .first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes
                  .compactMap({ $0 as? UIWindowScene }).first,
              var top = scene.keyWindow?.rootViewController else { return }
        while let shown = top.presentedViewController { top = shown }
        top.present(UIActivityViewController(activityItems: [url], applicationActivities: nil), animated: true)
    }
}
