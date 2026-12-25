import Foundation
import Observation

/// What "Pick a few artists" shows (0.53.0): the popular ones, similar ones under each picked one, and a search.
/// Who is picked: `ArtistPicking`.
@MainActor
@Observable
final class ArtistPicker {
    enum Status: Equatable {
        case loading, ready, failed
    }

    private(set) var page: ArtistPicking
    private(set) var status = Status.loading
    var query = ""
    /// Of the last search; nil: none yet for this one.
    private(set) var found: [BrowseArtist]?
    private(set) var searchFailed = false

    /// Followed before the page was opened.
    @ObservationIgnored private let before: Set<String>
    @ObservationIgnored private var askedSimilar: Set<String> = []
    @ObservationIgnored private let services: PageServices

    init(services: PageServices) {
        self.services = services
        let followed = services.collections.artists.map { BrowseArtist(id: $0.id, name: $0.name, photoURL: $0.photoURL) }
        before = Set(followed.map(\.id))
        page = ArtistPicking(followed: followed)
        askedSimilar = before
    }

    var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
    var canGoOn: Bool { !page.picked.isEmpty || !before.isEmpty }

    func loadPopular() async {
        guard status != .ready else { return }
        status = .loading
        do {
            let popular = try await YTMusicBrowse.popularArtists()
            page.addPopular(popular)
            status = .ready
            note("\(popular.count) popular")
        } catch {
            guard !Task.isCancelled else { return }
            status = .failed
            note("popular failed: \(BrowseFailure.detail(error))")
        }
    }

    /// Called again with every letter; the page cancels the last one.
    func search() async {
        let words = query.trimmingCharacters(in: .whitespaces)
        searchFailed = false
        guard !words.isEmpty else {
            found = nil
            return
        }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        do {
            let artists = try await YTMusicSearch().artists(words)
            guard !Task.isCancelled else { return }
            found = artists
        } catch {
            guard !Task.isCancelled else { return }
            found = nil
            searchFailed = true
            note("search failed: \(BrowseFailure.detail(error))")
        }
    }

    func tap(_ artist: BrowseArtist) {
        Haptics.light()
        guard page.toggle(artist) else { return }
        // Found by searching: back to the page, where it now stands first.
        if isSearching {
            query = ""
            found = nil
        }
        guard askedSimilar.insert(artist.id).inserted else { return }
        Task {
            guard let related = try? await YTMusicBrowse.artist(artist.id).related else {
                askedSimilar.remove(artist.id)
                return
            }
            if page.isPicked(artist.id) { page.addSimilar(related, to: artist.id) }
        }
    }

    /// Continue: the picked ones are in the Library, those let go aren't.
    func keep() {
        let changed = services.collections.follow(page.picked, insteadOf: before)
        note("\(page.picked.count) picked, \(changed) changed")
        if changed > 0 { services.mixes.artistsPicked() }
    }

    private func note(_ line: String) {
        services.metrics.recordQueueEvent("Pick artists: " + line)
    }
}
