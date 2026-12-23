import Observation
import UIKit
import os

/// The Home Screen icon (0.28.0). iOS keeps the choice; this reads it back and changes it.
@MainActor
@Observable
final class AppIcon {
    enum Choice: CaseIterable {
        /// The default (`AppIcon` in the asset catalog).
        case blueRibbon
        case audioRibbon

        /// The icon set's name; nil is the default icon.
        var alternateName: String? {
            switch self {
            case .blueRibbon: nil
            case .audioRibbon: "AudioRibbon"
            }
        }
    }

    static let shared = AppIcon()

    private(set) var current: Choice = .blueRibbon

    @ObservationIgnored private let log = Logger(subsystem: "com.naturelvr.musicapp", category: "appIcon")

    private init() { refresh() }

    /// Follows the icon iOS really shows.
    func refresh() {
        let name = UIApplication.shared.alternateIconName
        current = Choice.allCases.first { $0.alternateName == name } ?? .blueRibbon
    }

    /// iOS says "You have changed the icon" each time (Nikola, 23 Dec: fine), so only when it changes.
    func select(_ choice: Choice) {
        guard choice != current else { return }
        current = choice
        change(to: choice)
    }

    /// On an error the ring goes back to the icon that is really set.
    private func change(to choice: Choice) {
        Task {
            do {
                try await UIApplication.shared.setAlternateIconName(choice.alternateName)
            } catch {
                log.error("Icon change failed: \(error.localizedDescription, privacy: .public)")
                refresh()
            }
        }
    }
}
