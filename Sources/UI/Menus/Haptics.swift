import UIKit

/// The one light tap for liking, following, saving and adding (0.25.0).
@MainActor
enum Haptics {
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
