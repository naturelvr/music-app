import Foundation

/// What is saved to the account (0.54.0). Each kind is one or more named parts, so that a change sends little.
enum LibraryKind: String, Codable, CaseIterable, Sendable {
    /// `profile`, `profile-photo`
    case profile
    case settings
    case liked
    /// Artists, albums and YouTube playlists in the Library.
    case collections
    /// `playlist:<id>`, `cover:<id>`
    case playlists
    case history
    /// Every play, `plays:0001` and so on.
    case plays
    /// `imported:<service>`
    case imported
    /// Recent searches (0.55.0).
    case searches

    /// Played songs go in small groups, everything else shortly after the change.
    var delay: TimeInterval { self == .history || self == .plays ? 5 * 60 : 4 }

    static func of(_ part: String) -> LibraryKind? {
        switch part {
        case LibraryParts.photo: .profile
        case let name where name.hasPrefix("playlist:") || name.hasPrefix("cover:"): .playlists
        case let name where name.hasPrefix("plays:"): .plays
        case let name where name.hasPrefix("imported:"): .imported
        default: [LibraryKind.profile, .settings, .liked, .collections, .history, .searches].first { $0.rawValue == part }
        }
    }
}

enum LibraryParts {
    static let photo = "profile-photo"
    static func playlist(_ id: UUID) -> String { "playlist:" + id.uuidString.lowercased() }
    static func cover(_ id: UUID) -> String { "cover:" + id.uuidString.lowercased() }
    static func imported(_ service: String) -> String { "imported:" + service.lowercased() }

    static func coverID(_ part: String) -> UUID? {
        part.hasPrefix("cover:") ? UUID(uuidString: String(part.dropFirst(6))) : nil
    }

    // MARK: Plays

    /// Lines in one part. A full one never changes again.
    static let linesInPart = 1000

    static func plays(_ text: String) -> [(name: String, text: String)] {
        let lines = text.split(separator: "\n")
        return stride(from: 0, to: lines.count, by: linesInPart).map { start in
            let number = String(start / linesInPart + 1)
            return (name: "plays:" + String(repeating: "0", count: max(4 - number.count, 0)) + number,
                    text: lines[start..<min(start + linesInPart, lines.count)].joined(separator: "\n") + "\n")
        }
    }

    // MARK: What to send

    /// The parts that aren't on the server as they are here, and those of `kinds` that are gone here.
    /// Both by name with the hash of the contents.
    static func changes(here: [String: String], saved: [String: String], kinds: Set<LibraryKind>) -> (send: [String], remove: [String]) {
        let send = here.filter { saved[$0.key] != $0.value }.keys.sorted()
        let remove = saved.keys.filter { name in here[name] == nil && LibraryKind.of(name).map(kinds.contains) == true }.sorted()
        return (send, remove)
    }

    /// Several small parts go together, a large one alone.
    static func groups<Item>(_ items: [Item], size: (Item) -> Int, most: Int = 1_000_000, count: Int = 50) -> [[Item]] {
        var groups: [[Item]] = []
        var room = 0, places = 0
        for item in items {
            let bytes = size(item)
            if groups.isEmpty || bytes > room || places == 0 {
                groups.append([])
                room = most
                places = count
            }
            groups[groups.count - 1].append(item)
            room -= bytes
            places -= 1
        }
        return groups
    }
}
