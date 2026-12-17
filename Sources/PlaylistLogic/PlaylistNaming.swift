import Foundation

/// Names for new playlists (Flow 1). Pure; tested on Ubuntu.
enum PlaylistNaming {
    static let prefix = "My playlist #"

    /// "My playlist #N" with N the lowest positive integer whose name is not taken yet.
    /// Names are compared trimmed and case-insensitively ("my playlist #1" takes #1).
    static func suggestedName(existing: [String]) -> String {
        let taken = Set(existing.map(normalised))
        var n = 1
        while taken.contains(normalised(prefix + String(n))) { n += 1 }
        return prefix + String(n)
    }

    /// The name a playlist is created with: the typed text trimmed; empty or whitespace-only
    /// falls back to the suggestion. Duplicate typed names are allowed (as in Spotify).
    static func finalName(typed: String, existing: [String]) -> String {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? suggestedName(existing: existing) : trimmed
    }

    private static func normalised(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
