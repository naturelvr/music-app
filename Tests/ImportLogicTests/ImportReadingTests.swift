import Foundation
import Testing
@testable import ImportLogic

private struct NoInflate: Error {}

@Suite("Import: zip, tables, lists, times")
struct ImportReadingTests {
    @Test(arguments: [false, true]) func zipFilesAreRead(isLarge: Bool) throws {
        let inner = MadeUpZip.make([("c.json", Data("[1]".utf8))])
        let zip = try ZipFile(MadeUpZip.make([("a/", Data()), ("a/б.csv", Data("x,y".utf8)), ("inner.zip", inner)], isLarge: isLarge))
        #expect(zip.entries.map(\.name) == ["a/", "a/б.csv", "inner.zip"])
        #expect(zip.entries[0].isFolder)
        #expect(try zip.contents(of: zip.entries[1], limit: 100, inflate: { _, _ in throw NoInflate() }) == Data("x,y".utf8))
        let nested = try zip.contents(of: zip.entries[2], limit: 10_000, inflate: { _, _ in throw NoInflate() })
        #expect(try ZipFile(nested).entries.map(\.name) == ["c.json"])
    }

    @Test func badZipsAreRefused() throws {
        let zip = MadeUpZip.make([("a.csv", Data("hello".utf8))])
        #expect(throws: ZipFile.Problem.self) { try ZipFile(zip.prefix(60)) }
        #expect(throws: ZipFile.Problem.self) { try ZipFile(Data("hello".utf8)) }
        #expect(throws: ZipFile.Problem.self) { try ZipFile(Data([0x50, 0x4B, 0x03, 0x04])) }
        let locked = try ZipFile(MadeUpZip.make([("a.csv", Data("hello".utf8))], flags: 1))
        #expect(throws: ZipFile.Problem.self) { try locked.contents(of: locked.entries[0], limit: 100, inflate: { data, _ in data }) }
        let open = try ZipFile(zip)
        #expect(throws: ZipFile.Problem.self) { try open.contents(of: open.entries[0], limit: 4, inflate: { data, _ in data }) }
    }

    @Test func tables() {
        let text = "\u{FEFF}Name,Note,Third\r\n\"Smith, A\",\"say \"\"hi\"\"\",1\r\n\r\nplain,\"two\nlines\",\nlast,x,y"
        var rows: [[String]] = []
        CSVRows.forEach(in: Data(text.utf8)) { row in
            rows.append(row.texts)
            return true
        }
        #expect(rows == [["Name", "Note", "Third"], ["Smith, A", "say \"hi\"", "1"], ["plain", "two\nlines", ""], ["last", "x", "y"]])
        #expect(CSVRows.header(of: Data(text.utf8)) == ["Name", "Note", "Third"])
        #expect(CSVRows.header(of: Data()).isEmpty)
    }

    @Test func listsPieceByPiece() {
        func read(_ text: String) -> (isList: Bool, titles: [String?]) {
            var titles: [String?] = []
            let isList = ImportJSON.forEach(in: Data(text.utf8)) { titles.append(ImportJSON.text(ImportJSON.at($0, "t"))) }
            return (isList, titles)
        }
        #expect(read(#" [ {"t":"a"}, {"t":"b, ]}\" [","x":[1,{"y":2}]} ,{"t":3} ] "#).titles == ["a", "b, ]}\" [", "3"])
        // A damaged element, and a file that was cut off.
        #expect(read(#"[{"t":"a"},{"t":b},{"t":"c"},{"t":"#).titles == ["a", nil, "c", nil])
        #expect(read("[]").isList)
        #expect(read("[]").titles.isEmpty)
        #expect(!read(#"{"t":"a"}"#).isList)
        #expect(!read("").isList)
    }

    @Test func numbersAndTexts() {
        let root = ImportJSON.read(Data(#"{"a":1979,"b":true,"c":" x ","d":null,"e":"1.5","f":22.5}"#.utf8))
        #expect(ImportJSON.text(ImportJSON.at(root, "a")) == "1979")
        #expect(ImportJSON.text(ImportJSON.at(root, "b")) == nil)
        #expect(ImportJSON.bool(ImportJSON.at(root, "b")) == true)
        #expect(ImportJSON.text(ImportJSON.at(root, "c")) == "x")
        #expect(ImportJSON.at(root, "d") == nil)
        #expect(ImportJSON.number(ImportJSON.at(root, "e")) == 1.5)
        #expect(ImportJSON.number(ImportJSON.at(root, "f")) == 22.5)
        #expect(ImportJSON.at(root, "a", 0, "b") == nil)
    }

    @Test func times() {
        #expect(ImportTime.seconds("1970-01-01") == 0)
        #expect(ImportTime.seconds("2024-02-29T12:30:15Z") == 1_709_209_815)
        #expect(ImportTime.seconds("2024-02-29T12:30:15.987Z") == 1_709_209_815)
        #expect(ImportTime.seconds("2024-02-29T14:30:15+02:00") == 1_709_209_815)
        #expect(ImportTime.seconds("2024-02-29T07:00:15-0530") == 1_709_209_815)
        #expect(ImportTime.seconds("2024-02-29 12:30") == 1_709_209_800)
        #expect(ImportTime.seconds("20240229") == 1_709_164_800)
        #expect(ImportTime.seconds("2000-03-01") == 951_868_800)
        for wrong in ["", "yesterday", "2024-13-01", "20241301", "Zombie", "1:23"] { #expect(ImportTime.seconds(wrong) == nil) }
    }

    // MARK: The services' pages

    private func page(_ id: String, _ json: String) -> Data {
        Data("<html><script id=\"other\">{}</script><script id=\"\(id)\" type=\"application/json\">\(json)</script></html>".utf8)
    }

    @Test func spotifysPage() throws {
        let id = "37i9dQZF1DXcBWIGoYBM5M"
        let json = """
        {"props":{"pageProps":{"state":{"data":{"entity":{"name":"Road trip","subtitle":"Me","trackList":[
        {"uri":"spotify:track:0123456789012345678901","title":"Zombie","subtitle":"The Cranberries,\u{A0}Somebody","duration":306426,"isExplicit":false,"entityType":"track"},
        {"uri":"spotify:episode:1","title":"A talk","subtitle":"Someone","duration":100,"entityType":"episode"}]}}}}}}
        """
        let playlist = try ServicePages.spotifyPlaylist(page("__NEXT_DATA__", json))
        #expect(playlist == ServicePlaylist(name: "Road trip", songs: [
            ImportSong(title: "Zombie", artist: "The Cranberries, Somebody", seconds: 306.426, isExplicit: false, spotifyID: "0123456789012345678901"),
        ]))
        #expect(throws: ServicePages.Problem.notThere) {
            try ServicePages.spotifyPlaylist(page("__NEXT_DATA__", #"{"props":{"pageProps":{"status":404}}}"#))
        }
        #expect(throws: ServicePages.Problem.changed) { try ServicePages.spotifyPlaylist(Data("<html></html>".utf8)) }
        let state = Data(#"{"entities":{"items":{"spotify:playlist:\#(id)":{"content":{"totalCount":214}}}}}"#.utf8).base64EncodedString()
        #expect(ServicePages.spotifyTotal(page("initialState", state), id: id) == 214)
        #expect(ServicePages.spotifyTotal(Data("<html></html>".utf8), id: id) == nil)
        let song = #"{"props":{"pageProps":{"state":{"data":{"entity":{"title":"Zombie","duration":306000,"isExplicit":true}}}}}}"#
        let read = try ServicePages.spotifySong(page("__NEXT_DATA__", song))
        #expect(read.seconds == 306 && read.isExplicit == true)
    }

    @Test(arguments: [false, true]) func applesPage(isCut: Bool) throws {
        let more = isCut ? #","nextIntent":{"$kind":"PlaylistPaginationIntent"}"# : ""
        let json = """
        {"data":[{"data":{"sections":[{"itemKind":"containerDetailHeaderLockup","items":[{"title":"Evening","trackCount":1}]},
        {"itemKind":"trackLockup","items":[{"title":"Dreams","artistName":"Fleetwood Mac","duration":257800,"showExplicitBadge":false,
        "tertiaryLinks":[{"title":"Rumours"}]}]}]\(more)}}]}
        """
        let playlist = try ServicePages.applePlaylist(page("serialized-server-data", json))
        #expect(playlist == ServicePlaylist(name: "Evening", songs: [
            ImportSong(title: "Dreams", artist: "Fleetwood Mac", album: "Rumours", seconds: 257.8, isExplicit: false),
        ], isCut: isCut))
        #expect(throws: ServicePages.Problem.changed) { try ServicePages.applePlaylist(page("serialized-server-data", "{}")) }
    }
}
