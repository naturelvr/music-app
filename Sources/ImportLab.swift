import Foundation

/// Test only: when YouTube refuses GitHub's Mac, the answers are made up, so that the pages after finding can be seen.
enum ImportLab {
    static func find(_ song: ImportSong) async throws -> [ImportChoice] {
        do {
            return try await ImportRequests.find(song)
        } catch SearchError.refused {
            QueueTest.log("IMPORT made up: \(song.title)")
            return made(song)
        }
    }

    private static func made(_ song: ImportSong) -> [ImportChoice] {
        let number = song.title.unicodeScalars.reduce(UInt64(7)) { ($0 &* 31 &+ UInt64($1.value)) % 1_000_000_007 }
        func candidate(_ letter: String, _ seconds: Double) -> ImportCandidate {
            ImportCandidate(videoID: "mk" + String((String(number) + "000000000").prefix(8)) + letter, title: song.title, artist: song.artist, album: song.album,
                            duration: "\(Int(seconds) / 60):" + String(format: "%02d", Int(seconds) % 60))
        }
        let length = song.seconds ?? 200
        switch number % 9 {
        case 0: return []
        case 1, 2: return [ImportChoice(candidate: candidate("a", length + 14), doubt: ImportDoubt(secondsOff: 14)),
                           ImportChoice(candidate: candidate("b", length), doubt: ImportDoubt(version: "live"))]
        default: return [ImportChoice(candidate: candidate("a", length))]
        }
    }
}
