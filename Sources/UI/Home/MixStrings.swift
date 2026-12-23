import Foundation

/// Every UI string of the mixes (0.45.0). English only.
enum MixStrings {
    static let artistMix = String(localized: "mix.artistMix", defaultValue: "Artist mix")
    static let newEveryDay = String(localized: "mix.newEveryDay", defaultValue: "New every day")
    /// VoiceOver, on the check.
    static let kept = String(localized: "mix.kept", defaultValue: "In your Library")

    /// On Home: "with The Cranberries".
    static func line(_ mix: Mix) -> String {
        guard mix.kind == .listening, let other = mix.others.first else { return artistMix }
        return with(other)
    }

    /// On its page: "with The Cranberries, No Doubt and more".
    static func pageLine(_ mix: Mix) -> String {
        guard mix.kind == .listening, !mix.others.isEmpty else { return artistMix }
        let names = mix.others.prefix(2).joined(separator: ", ")
        return mix.others.count > 2 ? withMore(names) : with(names)
    }

    /// The queue's name.
    static func name(_ mix: Mix) -> String {
        let artist = mix.artist
        return String(localized: "mix.name", defaultValue: "\(artist) mix")
    }

    /// "Arctic Monkeys mix, 23 Dec", so another day's can be told apart.
    static func playlistName(_ mix: Mix) -> String {
        name(mix) + ", " + mix.made.formatted(.dateTime.day().month(.abbreviated))
    }

    private static func with(_ names: String) -> String {
        String(localized: "mix.with", defaultValue: "with \(names)")
    }

    private static func withMore(_ names: String) -> String {
        String(localized: "mix.withMore", defaultValue: "with \(names) and more")
    }
}
