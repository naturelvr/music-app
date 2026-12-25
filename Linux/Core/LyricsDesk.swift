import Foundation
import Observation

/// The iPhone app's `LyricsService` for the window: says when the lyrics of the song are there, with every time
/// already worked out by the shared rules (`LyricsTiming`), so the window only draws.
@MainActor
final class LyricsDesk {
    private let host: Host
    private lazy var service = LyricsService(metrics: Metrics())
    private var isWatching = false

    nonisolated init(host: Host) { self.host = host }

    func show(_ song: Song) {
        service.load(for: song)
        if !isWatching {
            isWatching = true
            watch()
        }
    }

    private func watch() {
        withObservationTracking { send(service.videoID ?? "", service.status) } onChange: {
            // Called before the change.
            Task { @MainActor in self.watch() }
        }
    }

    private func send(_ id: String, _ status: LyricsService.Status) {
        var message: [String: Any] = ["type": "lyrics", "id": id]
        switch status {
        case .loading: message["status"] = "loading"
        case .none: message["status"] = "none"
        case .failed: message["status"] = "failed"
        case let .loaded(lyrics):
            message["status"] = "loaded"
            message["still"] = lyrics.sync == .plain
            // Only the lines have times: a line lights up as a whole.
            message["byLine"] = lyrics.sync == .line
            message["credit"] = lyrics.source.credit.name
            message["rows"] = LyricsTiming.items(lyrics).map { Self.row($0, lyrics) }
        }
        host.send(message)
    }

    /// What rises one by one. Scripts whose letters join stay whole.
    private static func letters(_ text: String) -> [String] {
        text.unicodeScalars.contains { (0x0590...0x109F).contains($0.value) } ? [text] : text.map(String.init)
    }

    private static func row(_ item: LyricsTiming.Item, _ lyrics: Lyrics) -> [String: Any] {
        var row: [String: Any] = ["start": LyricsTiming.start(item, lyrics), "end": LyricsTiming.end(item, lyrics)]
        if case let .group(group) = item {
            row["lines"] = group.lines.map { index -> [String: Any] in
                let line = lyrics.lines[index]
                let (texts, words) = LyricsTiming.pieces(line)
                return ["small": index != group.main, "start": line.start, "end": LyricsTiming.lineEnd(lyrics, index),
                        // Each word: its pieces with their start, end and letters.
                        "words": words.map { pieces in
                            pieces.map { k -> [Any] in
                                let span = LyricsTiming.wordSpan(lyrics, line: index, word: k, count: texts.count)
                                return [texts[k], span.start, span.end, letters(texts[k])]
                            }
                        }]
            }
        }
        return row
    }
}
