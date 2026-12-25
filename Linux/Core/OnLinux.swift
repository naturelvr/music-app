// What the shared files in `Sources` expect and Linux doesn't have.
// `@_exported`: the requests are in a module of their own here, and the shared files only import Foundation.
@_exported import FoundationNetworking
import Foundation

/// Stands in for `Sources/Playback/Connectivity.swift`, which needs Apple's Network framework.
enum Connectivity {
    /// A network card is connected. A VPN's own interface doesn't count: it stays up without a network.
    static func isOnline() async -> Bool {
        let folder = "/sys/class/net"
        return (try? FileManager.default.contentsOfDirectory(atPath: folder))?.contains { name in
            FileManager.default.fileExists(atPath: "\(folder)/\(name)/device")
                && (try? String(contentsOfFile: "\(folder)/\(name)/operstate", encoding: .utf8))?.hasPrefix("up") == true
        } ?? false
    }

    static func waitUntilOnline() async {
        while await !isOnline() { try? await Task.sleep(for: .seconds(2)) }
    }
}

/// Stands in for `Sources/Playback/OfflineMode.swift`: Linux has no switch for it.
@MainActor
final class OfflineMode {
    static let shared = OfflineMode()
    let isOn = false
}

/// `LyricsService` writes into the debug screen's lyrics log.
@MainActor
final class Metrics {
    func recordLyrics(_ line: String) { Log.write("lyrics: \(line)") }
}

/// On the iPhone every app has a caches folder of its own. Here Foundation's is everybody's, and `LyricsCache`
/// deletes old folders in it, so the shared files get Vela's.
extension URL {
    static var cachesDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: copyName, directoryHint: .isDirectory)
    }

    /// "vela", or the name of another copy beside it (`main.cpp`).
    private static let copyName = ProcessInfo.processInfo.environment["VELA_COPY"].flatMap { $0.isEmpty ? nil : $0 } ?? "vela"
}

/// Small things kept between starts. Only used from the engine.
final class Kept: @unchecked Sendable {
    /// What is missing was never changed.
    struct Values: Codable, Equatable {
        var volume: Double?
        var autoplay: Bool?
        var evenVolume: Bool?
        /// "#0091ff"
        var accent: String?
        var libraryIsGrid: Bool?
        var libraryByTitle: Bool?
    }
    private let file: URL
    var values: Values {
        didSet { if values != oldValue { try? JSONEncoder().encode(values).write(to: file, options: .atomic) } }
    }

    init(folder: URL) {
        file = folder.appending(path: "window.json")
        values = (try? JSONDecoder().decode(Values.self, from: Data(contentsOf: file))) ?? Values()
    }
}

/// As in `Sources/Extraction/StreamResolver.swift`.
extension Duration {
    var milliseconds: Double {
        Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15
    }
}

/// Lines for the terminal, only with VELA_LOG=1.
enum Log {
    private static let isOn = ProcessInfo.processInfo.environment["VELA_LOG"] != nil
    private static let start = ContinuousClock.now

    static func write(_ text: @autoclosure () -> String) {
        guard isOn else { return }
        let line = String(format: "%8.0f ms  ", (ContinuousClock.now - start).milliseconds) + text() + "\n"
        FileHandle.standardError.write(Data(line.utf8))
    }
}

/// The texts of pages that don't open (`Sources/UI/ArtistStrings.swift`).
enum ArtistStrings {
    static let offline = "No internet connection."
    static let loadFailed = "Couldn’t load this page."
    static let noAlbum = "This song has no album on YouTube Music."
    static let noArtist = "This song has no artist page on YouTube Music."
}
