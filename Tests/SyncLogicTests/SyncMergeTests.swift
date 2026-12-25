import Foundation
import Testing
@testable import SyncLogic

private func json(_ text: String) -> Data { SyncValue(Data(text.utf8))!.data }
private func value(_ data: Data?) -> SyncValue? { SyncValue(data) }
private func ids(_ data: Data?, _ key: String = "videoID") -> [String] { value(data)?.list?.compactMap { $0[key]?.text } ?? [] }
private func at(_ seconds: Double) -> Date { Date(timeIntervalSinceReferenceDate: seconds) }

@Suite("Putting two versions together") struct SyncMergeTests {
    private func likes(_ songs: [(String, Double)]) -> Data {
        json("[" + songs.map { #"{"videoID":"\#($0.0)","title":"T","isExplicit":false,"likedAt":\#($0.1)}"# }.joined(separator: ",") + "]")
    }

    @Test func likesOfBothCount() {
        let base = likes([("b", 2), ("a", 1)])
        let merged = SyncMerge.merged("liked", base: base, mine: likes([("c", 3), ("b", 2), ("a", 1)]), theirs: likes([("d", 4), ("b", 2)]))
        #expect(ids(merged) == ["d", "c", "b"])
    }

    @Test func likedAgainComesBack() {
        let base = likes([("a", 1)])
        #expect(ids(SyncMerge.merged("liked", base: base, mine: likes([("a", 9)]), theirs: likes([]))) == ["a"])
        #expect(ids(SyncMerge.merged("liked", base: base, mine: likes([("a", 1), ("z", 0)]), theirs: likes([]))) == ["z"])
    }

    @Test func firstTimeKeepsEverything() {
        #expect(ids(SyncMerge.merged("liked", base: nil, mine: likes([("a", 1)]), theirs: likes([("b", 2)]))) == ["b", "a"])
        let settings = SyncMerge.merged("settings", base: nil, mine: json(#"{"autoplay":true,"values":{"x":"1"}}"#), theirs: json(#"{"autoplay":false,"dj":true,"values":{}}"#))
        #expect(value(settings) == value(json(#"{"autoplay":false,"dj":true,"values":{"x":"1"}}"#)))
    }

    @Test func collections() {
        func part(_ artists: String, _ albums: String) -> Data {
            func list(_ names: String) -> String { "[" + names.map { #"{"id":"\#($0)","savedAt":1}"# }.joined(separator: ",") + "]" }
            return json(#"{"artists":\#(list(artists)),"albums":\#(list(albums)),"playlists":[]}"#)
        }
        let merged = value(SyncMerge.merged("collections", base: part("ab", "x"), mine: part("abc", ""), theirs: part("b", "xy")))
        #expect(merged?["artists"]?.list?.compactMap { $0["id"]?.text } == ["b", "c"])
        #expect(merged?["albums"]?.list?.compactMap { $0["id"]?.text } == ["y"])
    }

    @Test func playsAreAddedUp() {
        func part(_ songs: [(String, Int, Double)]) -> Data {
            json("[" + songs.map { #"{"videoID":"\#($0.0)","playCount":\#($0.1),"lastPlayed":\#($0.2)}"# }.joined(separator: ",") + "]")
        }
        func counts(_ data: Data?) -> [String: Double] {
            Dictionary(uniqueKeysWithValues: (value(data)?.list ?? []).map { ($0["videoID"]!.text!, $0["playCount"]!.double!) })
        }
        let base = part([("a", 5, 10)])
        let merged = SyncMerge.merged("history", base: base, mine: part([("a", 7, 30), ("b", 1, 20)]), theirs: part([("a", 6, 25), ("b", 2, 24)]))
        #expect(counts(merged) == ["a": 8, "b": 3])
        #expect(ids(merged) == ["a", "b"])
        // No version both had: the higher one.
        #expect(counts(SyncMerge.merged("history", base: nil, mine: part([("a", 7, 30)]), theirs: part([("a", 6, 25)]))) == ["a": 7])
        // It had fallen off the end here and was played again.
        #expect(counts(SyncMerge.merged("history", base: base, mine: part([("a", 1, 30)]), theirs: part([("a", 6, 25)]))) == ["a": 7])
        let long = SyncMerge.merged("history", base: nil, mine: part((0..<400).map { ("m\($0)", 1, Double($0)) }), theirs: part((0..<400).map { ("t\($0)", 1, Double($0)) }))
        #expect(ids(long).count == 500)
    }

    @Test func newestSettingWins() {
        let base = json(#"{"autoplay":true,"crossfade":false,"values":{"accent":"red","look":"a"}}"#)
        let mine = SyncMerge.stamped("settings", old: base, new: json(#"{"autoplay":false,"crossfade":false,"values":{"accent":"blue","look":"a"}}"#), at: at(10))
        let theirs = SyncMerge.stamped("settings", old: base, new: json(#"{"autoplay":true,"crossfade":true,"values":{"accent":"green","look":"b"}}"#), at: at(20))
        for merged in [SyncMerge.merged("settings", base: base, mine: mine, theirs: theirs), SyncMerge.merged("settings", base: base, mine: theirs, theirs: mine)] {
            #expect(value(merged)?["autoplay"] == .yes(false))
            #expect(value(merged)?["crossfade"] == .yes(true))
            #expect(value(merged)?["values"] == .object(["accent": .text("green"), "look": .text("b")]))
        }
    }

    @Test func nothingChangedIsTheSameBytes() {
        let base = SyncMerge.stamped("profile", old: json(#"{"name":"A"}"#), new: json(#"{"name":"B"}"#), at: at(5))
        #expect(value(base)?["times"]?["name"] == .whole(5))
        // The app writes it without the times.
        #expect(SyncMerge.stamped("profile", old: base, new: json(#"{"name":"B"}"#), at: at(9)) == base)
        // Another change keeps the first one's time.
        let more = SyncMerge.stamped("profile", old: base, new: json(#"{"name":"B","x":1}"#), at: at(9))
        #expect(value(more)?["times"] == .object(["name": .whole(5), "x": .whole(9)]))
    }

    // MARK: Playlists

    private func playlist(_ songs: String, name: String = "P", note: String? = nil, times: Double = 1) -> Data {
        let list = songs.map { #"{"addedAt":\#(times),"song":{"videoID":"\#($0)"}}"# }.joined(separator: ",")
        return json(#"{"id":"1","name":"\#(name)","createdAt":0,"songs":[\#(list)]\#(note.map { #","description":"\#($0)""# } ?? "")}"#)
    }
    private func order(_ data: Data?) -> String { value(data)?["songs"]?.list?.compactMap { $0["song"]?["videoID"]?.text }.joined() ?? "" }
    private let name = "playlist:1"

    @Test func songsOfBothStay() {
        let base = playlist("abcd")
        #expect(order(SyncMerge.merged(name, base: base, mine: playlist("xabcd"), theirs: playlist("acdy"))) == "xacdy")
        #expect(order(SyncMerge.merged(name, base: base, mine: playlist("abxcd"), theirs: playlist("dcba"))) == "dcbxa")
    }

    @Test func oneReordersTheOtherAdds() {
        let base = playlist("abcd")
        let mine = SyncMerge.stamped(name, old: base, new: playlist("dcba"), at: at(5))
        #expect(order(SyncMerge.merged(name, base: base, mine: mine, theirs: playlist("nabcd"))) == "ndcba")
        let theirs = SyncMerge.stamped(name, old: base, new: playlist("badc"), at: at(6))
        #expect(order(SyncMerge.merged(name, base: base, mine: mine, theirs: theirs)) == "badc")
        #expect(order(SyncMerge.merged(name, base: base, mine: theirs, theirs: mine)) == "badc")
    }

    @Test func nameAndNoteOfBoth() {
        let base = playlist("ab")
        let mine = SyncMerge.stamped(name, old: base, new: playlist("ab", name: "Mine"), at: at(5))
        let theirs = SyncMerge.stamped(name, old: base, new: playlist("ab", note: "Theirs"), at: at(6))
        let merged = value(SyncMerge.merged(name, base: base, mine: mine, theirs: theirs))
        #expect(merged?["name"] == .text("Mine"))
        #expect(merged?["description"] == .text("Theirs"))
    }

    @Test func deletedStaysDeleted() {
        #expect(SyncMerge.merged(name, base: playlist("a"), mine: nil, theirs: playlist("ab")) == nil)
        #expect(SyncMerge.merged(name, base: playlist("a"), mine: playlist("ab"), theirs: nil) == nil)
        #expect(SyncMerge.merged(name, base: nil, mine: playlist("ab"), theirs: nil) != nil)
        // The likes are never deleted as a whole.
        #expect(SyncMerge.merged("liked", base: likes([]), mine: likes([("a", 1)]), theirs: nil) == likes([("a", 1)]))
    }

    // MARK: Plays

    @Test func linesOfEachDevice() {
        let old = "1\n2\n", theirs = "x\ny\n", log = "1\n2\nx\nmine\n"
        #expect(SyncPlays.own(log: log, others: [old, theirs], device: "ab") == ["plays:ab:0001": "mine\n"])
        #expect(SyncPlays.missing(in: log, from: [old, theirs]) == ["y"])
        let long = (0..<2500).map(String.init).joined(separator: "\n")
        #expect(SyncPlays.own(log: long, others: [], device: "ab").keys.sorted() == ["plays:ab:0001", "plays:ab:0002", "plays:ab:0003"])
        #expect(SyncMerge.merged("plays:ab:0001", base: Data("a\n".utf8), mine: Data("a\nb\n".utf8), theirs: Data("a\nc\n".utf8)) == Data("a\nc\nb\n".utf8))
    }

    @Test func importedHistory() {
        func part(_ plays: [(String, Int32)]) -> Data {
            var songs: [String] = [], numbers: [Int32] = []
            for (song, start) in plays {
                if !songs.contains(song) { songs.append(song) }
                numbers += [Int32(songs.firstIndex(of: song)!), start, 100, 1]
            }
            let bytes = numbers.map(\.littleEndian).withUnsafeBytes { Data($0) }.base64EncodedString()
            return json(#"{"songs":[\#(songs.map { #"{"title":"\#($0)","artist":"A"}"# }.joined(separator: ","))],"numbers":"\#(bytes)"}"#)
        }
        let merged = SyncMerge.merged("imported:spotify", base: part([("a", 1)]), mine: part([("a", 1), ("b", 3)]), theirs: part([("a", 1), ("c", 2), ("b", 5)]))
        #expect(merged == part([("a", 1), ("c", 2), ("b", 3), ("b", 5)]))
    }

    @Test func whatCantBeReadStaysAway() {
        let good = likes([("a", 1)])
        #expect(SyncMerge.merged("liked", base: nil, mine: Data("rubbish".utf8), theirs: good) == good)
        #expect(SyncMerge.merged("liked", base: nil, mine: good, theirs: Data("rubbish".utf8)) == good)
    }

    @Test func numbersKeepTheirValue() {
        let text = #"{"a":788918400.123457,"b":3,"c":true,"d":null,"e":-0.001,"f":"x/y"}"#
        #expect(String(decoding: json(text), as: UTF8.self) == text)
    }
}
