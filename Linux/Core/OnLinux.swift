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

/// The two texts `YTMusicBrowse` asks for (`Sources/UI/ArtistStrings.swift`). No artist pages in the trial, so they
/// are never shown.
enum ArtistStrings {
    static let offline = "No internet connection."
    static let loadFailed = "Couldn’t load this page."
}
