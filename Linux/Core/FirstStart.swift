import Foundation

/// The first start's pages, by the iPhone's rules (`Sources/UI/FirstStart`): the name and photo, and "Pick a few artists", which an
/// empty Home opens too. When it is shown: `Account`.
@MainActor
final class FirstStart {
    /// Who is on the page. Similar ones stand right behind the picked one, as drawn; on the iPhone they get a row of their own.
    private struct Page {
        var shown: [BrowseArtist] = []
        var picked: [BrowseArtist] = []

        func isPicked(_ id: String) -> Bool { picked.contains { $0.id == id } }

        mutating func add(_ artists: [BrowseArtist], behind id: String? = nil, most: Int = .max) {
            var known = Set(shown.map(\.id))
            let new = artists.filter { known.insert($0.id).inserted }.prefix(most)
            let place = id.flatMap { id in shown.firstIndex { $0.id == id } }.map { $0 + 1 } ?? shown.count
            shown.insert(contentsOf: new, at: place)
        }

        /// True: picked now. One found by searching joins the page, at the top.
        mutating func toggle(_ artist: BrowseArtist) -> Bool {
            if let place = picked.firstIndex(where: { $0.id == artist.id }) {
                picked.remove(at: place)
                return false
            }
            picked.append(artist)
            if !shown.contains(where: { $0.id == artist.id }) { shown.insert(artist, at: 0) }
            return true
        }
    }

    private enum Status: String { case loading, ready, failed }

    private static let similarShown = 3
    private static let photoSide = 600

    private let host: Host
    private let book: SongBook
    private let library: Library
    private let home: Home

    private var page = Page()
    private var status = Status.loading
    /// Followed before the page was opened.
    private var before: Set<String> = []
    private var askedSimilar: Set<String> = []
    private var found: [BrowseArtist] = []
    private var loading: Task<Void, Never>?
    private var searching: Task<Void, Never>?
    /// Counts openings: what was asked for an earlier one doesn't come in.
    private var round = 0

    nonisolated init(host: Host, book: SongBook, library: Library, home: Home) {
        self.host = host
        self.book = book
        self.library = library
        self.home = home
    }

    /// False: it isn't about the first start.
    func act(_ action: String, _ first: String, _ second: String) -> Bool {
        switch action {
        case "profile":
            let photo = URL(string: second).flatMap { try? Data(contentsOf: $0) }.flatMap { host.square($0, side: Self.photoSide) }
            library.profile(name: first, photo: photo)
        case "artists": open()
        case "loadArtists": loadPopular()
        case "findArtists": find(first)
        case "pickArtist": pick(first)
        case "keepArtists": keep()
        default: return false
        }
        return true
    }

    // MARK: Pick a few artists

    private func open() {
        round += 1
        loading?.cancel()
        searching?.cancel()
        let followed = library.contents.artists.sorted { $0.savedAt > $1.savedAt }.map { BrowseArtist(id: $0.id, name: $0.name, photoURL: $0.photoURL) }
        page = Page(shown: followed, picked: followed)
        before = Set(followed.map(\.id))
        askedSimilar = before
        found = []
        loadPopular()
    }

    private func loadPopular() {
        status = .loading
        tell()
        let round = round
        loading = Task {
            do {
                let popular = try await YTMusicBrowse.popularArtists()
                guard round == self.round else { return }
                page.add(popular)
                // An answer without artists is no page to pick from.
                status = page.shown.isEmpty ? .failed : .ready
                Log.write("artists: \(popular.count) popular")
            } catch {
                guard round == self.round else { return }
                status = .failed
                Log.write("artists: \(BrowseFailure.detail(error))")
            }
            tell()
        }
    }

    private func row(_ artist: BrowseArtist) -> [String: Any] {
        ["id": artist.id, "name": artist.name, "covers": book.covers(artist.photoURL, width: 112), "isPicked": page.isPicked(artist.id)]
    }

    private func tell() {
        host.send(["type": "artists", "status": status.rawValue, "items": page.shown.map(row), "count": page.picked.count,
                   "canGoOn": !page.picked.isEmpty || !before.isEmpty])
    }

    private func find(_ text: String) {
        searching?.cancel()
        let words = text.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return found = [] }
        searching = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            var problem = ""
            do {
                let artists = try await YTMusicSearch().artists(words)
                guard !Task.isCancelled else { return }
                found = artists
                if artists.isEmpty { problem = "No artists found" }
            } catch {
                guard !Task.isCancelled else { return }
                found = []
                problem = "Couldn’t load artists"
                Log.write("artists: the search failed: \(BrowseFailure.detail(error))")
            }
            host.send(["type": "foundArtists", "items": found.map(row), "problem": problem])
        }
    }

    private func pick(_ id: String) {
        guard let artist = (page.shown + found).first(where: { $0.id == id }) else { return }
        let isPicked = page.toggle(artist)
        tell()
        guard isPicked, askedSimilar.insert(id).inserted else { return }
        let round = round
        Task {
            let related = try? await YTMusicBrowse.artist(id).related
            guard round == self.round else { return }
            guard let related else {
                askedSimilar.remove(id)
                return
            }
            guard page.isPicked(id) else { return }
            page.add(related, behind: id, most: Self.similarShown)
            tell()
        }
    }

    /// Continue: the picked ones are in the library, those let go aren't.
    private func keep() {
        guard library.follow(page.picked, insteadOf: before) else { return }
        Task {
            await library.arrived()
            home.artistsPicked()
        }
    }
}
