import AVFoundation
import Foundation
#if canImport(MusicUnderstanding)
import MusicUnderstanding
#endif

/// Reads what the DJ has to know from a song's file, with Apple's Music Understanding (0.47.0): on the
/// phone, without a network. Only for whole files, not for songs that play in pieces.
enum SongMusicReader {
    struct Failed: LocalizedError {
        let errorDescription: String?
    }

    /// `length`: the song's real one. The file itself may say twice as much (YouTube's do).
    static func read(_ file: URL, length: Double) async throws -> SongMusic {
        #if canImport(MusicUnderstanding)
        guard #available(iOS 27, macOS 27, *) else { throw Failed(errorDescription: "needs iOS 27") }
        let asset = AVURLAsset(url: file, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let session = try await MusicUnderstandingSession(asset: asset)
        let result = try await withTaskCancellationHandler {
            try await session.analyze(for: [.rhythm, .key, .loudness, .instrumentActivity])
        } onCancel: {
            Task { await session.cancel() }
        }
        try Task.checkCancellation()
        guard let rhythm = result.rhythm, length > 0 else {
            throw Failed(errorDescription: "no rhythm in the answer")
        }
        let singing = (result.instrumentActivity?.ranges[.vocal] ?? []).map(span).sorted { $0.from < $1.from }
        let levels = (result.loudness?.momentary ?? []).map { SongMusic.Level(time: $0.time.seconds, loudness: Double($0.value)) }
            .filter { $0.time <= length }
        return SongMusic(length: length,
                         beats: rhythm.beats.map(\.seconds).filter { $0 <= length }.sorted(),
                         bars: rhythm.bars.map(\.seconds).filter { $0 <= length }.sorted(),
                         keys: result.key?.ranges.map(key) ?? [],
                         singing: singing,
                         music: SongMusic.music(levels: levels, loudness: Double(result.loudness?.integrated.value ?? -14),
                                                singing: singing, length: length))
        #else
        throw Failed(errorDescription: "built without Music Understanding")
        #endif
    }

    #if canImport(MusicUnderstanding)
    @available(iOS 27, macOS 27, *)
    private static func span(_ range: CMTimeRange) -> SongMusic.Span {
        .init(from: range.start.seconds, to: range.end.seconds)
    }

    @available(iOS 27, macOS 27, *)
    private static func key(_ value: MusicUnderstandingSession.RangedValue<KeyResult.KeySignature>) -> SongMusic.Key {
        .init(span: span(value.range), tonic: number(of: value.value.tonic), isMinor: value.value.mode == .minor)
    }

    @available(iOS 27, macOS 27, *)
    private static func number(of tonic: KeyResult.Tonic) -> Int {
        switch tonic {
        case .c: 0
        case .cSharp, .dFlat: 1
        case .d: 2
        case .dSharp, .eFlat: 3
        case .e: 4
        case .f: 5
        case .fSharp, .gFlat: 6
        case .g: 7
        case .gSharp, .aFlat: 8
        case .a: 9
        case .aSharp, .bFlat: 10
        case .b: 11
        }
    }
    #endif
}
