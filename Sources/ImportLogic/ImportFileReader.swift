import Foundation

/// What a service's file holds.
struct ImportFileContents: Equatable, Sendable {
    let service: ImportService
    var playlists: [ServicePlaylist] = []
    /// Liked songs (Spotify), or the songs in the library.
    var liked: ServicePlaylist?
    var plays = ImportedPlays()
    /// Plays and songs in the file that couldn't be read.
    var unreadPlays = 0
    var unreadSongs = 0
    /// Files of the service that couldn't be read at all, by name.
    var unreadFiles: [String] = []
    /// Google's history as a web page instead of JSON.
    var hasUnreadableHistory = false

    var isEmpty: Bool { playlists.isEmpty && liked == nil && plays.isEmpty && !hasUnreadableHistory }
}

enum ImportFileProblem: Error, Equatable {
    /// Nothing in it that one of the services sends.
    case unknown
    /// Files of different services at once.
    case severalServices
    case damaged
    case needsPassword
    case tooLarge
}

/// Reads the files the services send, one or several, zipped or not. Recognised by what is in them, never by
/// their names: people rename files, and Google translates its names.
struct ImportFileReader {
    /// More than any of these files has. Protects the phone's memory.
    static let largest = 900_000_000

    private let inflate: ZipFile.Inflate
    private var spotify = SpotifyFiles()
    private var apple = AppleFiles()
    private var youtube = YouTubeFiles()
    private var problem: ImportFileProblem?

    init(inflate: @escaping ZipFile.Inflate) {
        self.inflate = inflate
    }

    mutating func add(_ data: Data, name: String) {
        add(data, name: name, depth: 0)
    }

    private mutating func add(_ data: Data, name: String, depth: Int) {
        if ZipFile.isZip(data) {
            guard depth < 4 else { return }
            do {
                let zip = try ZipFile(data)
                for entry in zip.entries where Self.isWorthOpening(entry.name) && !entry.isFolder {
                    do {
                        let contents = try zip.contents(of: entry, limit: Self.largest, inflate: inflate)
                        add(contents, name: Self.fileName(entry.name), depth: depth + 1)
                    } catch {
                        note(error, file: Self.fileName(entry.name))
                    }
                }
            } catch {
                note(error, file: name)
            }
            return
        }
        read(data, name: name)
    }

    private mutating func note(_ error: any Error, file: String) {
        switch error as? ZipFile.Problem {
        case .needsPassword: problem = .needsPassword
        case .tooLarge: problem = .tooLarge
        default: problem = .damaged
        }
        youtube.unreadFiles.append(file)
        spotify.unreadFiles.append(file)
        apple.unreadFiles.append(file)
    }

    /// Google's zip can also hold every video a person uploaded.
    private static func isWorthOpening(_ path: String) -> Bool {
        if path.hasPrefix("__MACOSX") || fileName(path).hasPrefix("._") { return false }
        return ["json", "csv", "zip", "html", "htm", "txt"].contains((path as NSString).pathExtension.lowercased())
    }

    private static func fileName(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    private mutating func read(_ data: Data, name: String) {
        // Spaces and the mark some programs put in front.
        let skipped: Set<UInt8> = [9, 10, 13, 32, 0xEF, 0xBB, 0xBF]
        switch data.prefix(64).first(where: { !skipped.contains($0) }) {
        case UInt8(ascii: "["):
            readList(data, name: name)
        case UInt8(ascii: "{"):
            guard let object = ImportJSON.read(data) as? ImportJSON.Object else {
                if SpotifyFiles.looksLikePlaylists(data) { spotify.unreadFiles.append(name) }
                return
            }
            spotify.read(object)
        case UInt8(ascii: "<"):
            youtube.readPage(data)
        default:
            let header = CSVRows.header(of: data)
            guard header.count > 1 else { return }
            if !apple.readTable(data, header: header) { youtube.readTable(data, header: header, name: name) }
        }
    }

    private mutating func readList(_ data: Data, name: String) {
        // One element says whose it is.
        var first: ImportJSON.Object?
        ImportJSON.forEach(in: data.prefix(200_000)) { element in
            if first == nil { first = element as? ImportJSON.Object }
        }
        guard let first else { return }
        if SpotifyFiles.isHistory(first) {
            spotify.readHistory(data, name: name)
        } else if YouTubeFiles.isHistory(first) {
            youtube.readHistory(data, name: name)
        } else {
            apple.readList(data, first: first)
        }
    }

    /// Everything read, or why there is nothing.
    func finish() throws(ImportFileProblem) -> ImportFileContents {
        let found = [spotify.contents(), apple.contents(), youtube.contents()].filter { !$0.isEmpty }
        guard let only = found.first else { throw problem ?? .unknown }
        guard found.count == 1 else { throw .severalServices }
        return only
    }
}
