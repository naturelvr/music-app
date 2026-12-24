import Testing
@testable import BrowseLogic

@Suite("An album known only by name (0.51.0)")
struct NamedAlbumTests {
    private func release(_ title: String, _ artist: String, _ kind: ReleaseKind = .album) -> SearchAlbum {
        SearchAlbum(release: BrowseRelease(id: "\(title)|\(kind.rawValue)", title: title, kind: kind, year: nil), artist: artist, artistID: nil, isExplicit: false)
    }

    private func pick(_ title: String, _ artist: String, _ found: [SearchAlbum]) -> String? {
        NamedAlbum.pick(title, by: artist, from: found)?.release.id
    }

    @Test("The album of that name, never another one of the artist or somebody else's")
    func byName() {
        let found = [release("Harbour", "Ann", .single), release("Sea", "Bob"), release("Sea", "Ann, Bob")]
        #expect(pick("sea", "Ann", found) == "Sea|album")
        #expect(pick("Lake", "Ann", found) == nil)
        #expect(pick("Sea", "Eve", found) == nil)
        #expect(pick("Sea", "", found) == nil)
    }

    @Test("The album before the single of the same name")
    func albumFirst() {
        let found = [release("Sea", "Ann", .single), release("Sea", "Ann")]
        #expect(pick("Sea", "Ann", found) == "Sea|album")
        #expect(pick("Sea - Single", "Ann", [found[0]]) == "Sea|single")
    }

    @Test("Another edition only when that one isn't there, and never a live album")
    func editions() {
        let found = [release("Sea (Live)", "Ann"), release("Sea", "Ann"), release("Sea (Deluxe)", "Ann")]
        #expect(pick("Sea (Deluxe)", "Ann", found) == "Sea (Deluxe)|album")
        #expect(pick("Sea (Deluxe Edition) [Remastered]", "Ann", found) == "Sea|album")
        #expect(pick("Sea (+ Bonus)", "Ann", [release("Sea (+ Bonus 2.0)", "Ann")]) == "Sea (+ Bonus 2.0)|album")
        #expect(pick("Sea", "Ann", [found[0]]) == nil)
        #expect(pick("Sea (Remix)", "Ann", [found[0]]) == nil)
        #expect(pick("Unplugged by the Sea (Live)", "Ann", [release("Unplugged by the Sea", "Ann")]) == "Unplugged by the Sea|album")
        #expect(pick("(By the) Sea (Deluxe)", "Ann", [release("(By the) Sea", "Ann")]) == "(By the) Sea|album")
    }

    @Test("A soundtrack is by various artists")
    func collections() {
        #expect(pick("Film Songs", "Ann", [release("Film Songs", "Various Artists")]) == "Film Songs|album")
    }
}
