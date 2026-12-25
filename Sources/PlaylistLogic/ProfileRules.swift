import Foundation

/// The own name (0.53.0): shown in Settings and on the own playlists. Pure; tested on Ubuntu.
enum ProfileRules {
    static let maxNameLength = 30
    /// The name that stood in the app before one could be set: it stays on phones that had music by then.
    static let olderName = "nikola"

    /// One line without spaces around it; nil: no name.
    static func cleaned(_ typed: String) -> String? {
        let line = typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let name = line.prefix(maxNameLength).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    /// In the circle while there is no photo.
    static func initial(_ name: String?) -> String? {
        name.flatMap(cleaned)?.first.map { String($0).uppercased() }
    }
}

/// When the first start (welcome, name, music) is shown: once, on a phone with nothing in Vela.
enum FirstStartRules {
    enum Stage: String, Codable, Sendable {
        /// Shown, but not finished: Vela was closed on the way.
        case started
        case done
    }

    enum Decision: Equatable {
        case show
        /// Straight to Home.
        case pass
        /// Vela was used before there was a first start.
        case adopt
        /// The files can't be read yet (the phone wasn't unlocked): nothing is decided.
        case wait
    }

    static func decide(stage: Stage?, isLoaded: Bool, isEmpty: Bool) -> Decision {
        guard isLoaded else { return .wait }
        return switch stage {
        case .done: .pass
        case .started: .show
        case nil: isEmpty ? .show : .adopt
        }
    }
}
