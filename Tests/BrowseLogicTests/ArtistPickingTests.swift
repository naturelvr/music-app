import Foundation
import Testing
@testable import BrowseLogic

private func artist(_ id: String) -> BrowseArtist { BrowseArtist(id: id, name: id.uppercased(), photoURL: nil) }
private func artists(_ ids: String...) -> [BrowseArtist] { ids.map(artist) }

@Suite("Pick a few artists")
struct ArtistPickingTests {
    @Test func followedStandFirstAndArePicked() {
        var page = ArtistPicking(followed: artists("a", "b"))
        page.addPopular(artists("c", "a", "c", "d"))
        #expect(page.shown.map(\.id) == ["a", "b", "c", "d"])
        #expect(page.picked.map(\.id) == ["a", "b"])
    }

    @Test func pickAndLetGo() {
        var page = ArtistPicking()
        page.addPopular(artists("a", "b"))
        let first = page.toggle(artist("b")), second = page.toggle(artist("a"))
        #expect(first && second)
        #expect(page.picked.map(\.id) == ["b", "a"])
        let again = page.toggle(artist("b"))
        #expect(!again)
        #expect(!page.isPicked("b"))
        // Still on the page.
        #expect(page.shown.map(\.id) == ["a", "b"])
    }

    @Test func foundBySearchingJoinsThePage() {
        var page = ArtistPicking()
        page.addPopular(artists("a", "b"))
        page.toggle(artist("z"))
        #expect(page.shown.map(\.id) == ["z", "a", "b"])
    }

    /// The row of the tapped one stays as it is; the new ones are the next row.
    @Test func similarOnesUnderTheRow() {
        var page = ArtistPicking()
        page.addPopular(artists("a", "b", "c", "d", "e", "f"))
        page.addSimilar(artists("b", "x", "y", "x", "z", "w"), to: "b")
        #expect(page.shown.map(\.id) == ["a", "b", "c", "x", "y", "z", "d", "e", "f"])
        page.addSimilar(artists("q"), to: "f")
        #expect(page.shown.last?.id == "q")
        page.addSimilar(artists("n"), to: "gone")
        #expect(page.shown.count == 10)
    }

    @Test func similarOnesUnderAShortLastRow() {
        var page = ArtistPicking()
        page.addPopular(artists("a", "b", "c", "d"))
        page.addSimilar(artists("x"), to: "d")
        #expect(page.shown.map(\.id) == ["a", "b", "c", "d", "x"])
    }

    @Test func mostFamousFirst() {
        func one(_ id: String, _ subscribers: Double) -> ChartArtist { ChartArtist(artist: artist(id), subscribers: subscribers) }
        let both = [one("a", 5), one("b", 80), one("c", 0), one("b", 80), one("d", 80), one("e", 0)]
        #expect(ArtistPicking.mostFamous(both).map(\.id) == ["b", "d", "a", "c", "e"])
        #expect(ArtistPicking.mostFamous((0..<90).map { one("x\($0)", 1) }).count == 42)
        #expect(ArtistPicking.subscribers("53.5M subscribers") == 53_500_000)
        #expect(ArtistPicking.subscribers("893K subscribers") == 893_000)
        #expect(ArtistPicking.subscribers("1,204 subscribers") == 1204)
        #expect(ArtistPicking.subscribers("Artist") == 0)
        #expect(ArtistPicking.subscribers("") == 0)
    }

    /// Made-up rows in the shape of YouTube Music's charts and artist search (25 Dec 2026).
    @Test func rowsOfArtists() throws {
        func row(_ id: String, _ name: String, page: String = "MUSIC_PAGE_TYPE_ARTIST") -> String {
            """
            {"musicResponsiveListItemRenderer":{"thumbnail":{"musicThumbnailRenderer":{"thumbnail":{"thumbnails":[
            {"url":"https://example.com/\(id)=w60","width":60},{"url":"https://example.com/\(id)=w120","width":120}]}}},
            "flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"\(name)"}]}}},
            {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"5M subscribers"}]}}}],
            "navigationEndpoint":{"browseEndpoint":{"browseId":"\(id)","browseEndpointContextSupportedConfigs":
            {"browseEndpointContextMusicConfig":{"pageType":"\(page)"}}}}}}
            """
        }
        let rows = [row("UC1", "The Night Owls"), row("UC2", "Mara Lind"), row("UC1", "The Night Owls"),
                    row("VL3", "A chart", page: "MUSIC_PAGE_TYPE_PLAYLIST"), row("UC4", "")].joined(separator: ",")
        let found = try BrowseParser.artistRows(Data(#"{"contents":[{"musicCarouselShelfRenderer":{"contents":[\#(rows)]}}]}"#.utf8))
        #expect(found.map(\.name) == ["The Night Owls", "Mara Lind"])
        let chart = try BrowseParser.chartRows(Data(#"{"contents":[\#(rows)]}"#.utf8))
        #expect(chart.map(\.subscribers) == [5_000_000, 5_000_000])
        #expect(found.first?.photoURL == "https://example.com/UC1=w120")
        #expect(try BrowseParser.artistRows(Data(#"{"contents":{}}"#.utf8)).isEmpty)
        #expect(throws: BrowseParseError.self) { try BrowseParser.artistRows(Data("no".utf8)) }
    }
}
