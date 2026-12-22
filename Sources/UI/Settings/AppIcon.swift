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

    func select(_ choice: Choice) {
        guard choice != current else { return }
        current = choice
        if !changeSilently(to: choice) { changeOfficially(to: choice) }
    }

    /// The official call always shows "You have changed the icon". UIKit's own method below it
    /// doesn't (Nikola, 22 Dec: no pop-up). It is private: fine with SideStore, not for the
    /// App Store. False when this iOS doesn't have it.
    private func changeSilently(to choice: Choice) -> Bool {
        typealias Completion = @convention(block) @Sendable (NSError?) -> Void
        typealias Method = @convention(c) (UIApplication, Selector, NSString?, @escaping Completion) -> Void
        let app = UIApplication.shared
        let selector = NSSelectorFromString("_setAlternateIconName:completionHandler:")
        guard app.responds(to: selector), let implementation = app.method(for: selector) else { return false }
        let method = unsafeBitCast(implementation, to: Method.self)
        // Sendable: UIKit may call it off the main thread.
        let completion: Completion = { error in
            guard let message = error?.localizedDescription else { return }
            Task { @MainActor in
                let icon = AppIcon.shared
                icon.log.error("Silent icon change failed: \(message, privacy: .public)")
                // Not when another icon was picked meanwhile.
                if icon.current == choice { icon.changeOfficially(to: choice) }
            }
        }
        method(app, selector, choice.alternateName.map { $0 as NSString }, completion)
        return true
    }

    /// With iOS's pop-up. On an error the ring goes back to the icon that is really set.
    private func changeOfficially(to choice: Choice) {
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
