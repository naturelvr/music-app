import Foundation

/// The loudness of played songs by video id, so a saved song has it before its first sound
/// (0.44.0). Only for songs that are saved on the phone: about 1,200 at most.
@MainActor
struct SongLoudness {
    private static let key = "playback.loudness"
    private var values = UserDefaults.standard.dictionary(forKey: SongLoudness.key) as? [String: Double] ?? [:]
    /// Asked since the app started; a song YouTube says nothing about isn't asked again and again.
    private var asked: Set<String> = []

    subscript(videoID: String) -> Double? { values[videoID] }

    /// True the first time.
    mutating func shouldAsk(_ videoID: String) -> Bool {
        values[videoID] == nil && asked.insert(videoID).inserted
    }

    mutating func set(_ loudness: Double, for videoID: String) {
        guard values[videoID] != loudness else { return }
        values[videoID] = loudness
        UserDefaults.standard.set(values, forKey: Self.key)
    }

    mutating func keep(only videoIDs: Set<String>) {
        let kept = values.filter { videoIDs.contains($0.key) }
        guard kept.count != values.count else { return }
        values = kept
        UserDefaults.standard.set(values, forKey: Self.key)
    }
}
