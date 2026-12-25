import Foundation
import Testing
@testable import SyncLogic

/// A phone with lists of its own. They write a part in their own way and don't know the field "note".
private struct Phone {
    var desk = SyncDesk()
    var lists: [String: Data] = [:]

    static func own(_ data: Data) -> Data {
        guard var value = SyncValue(data) else { return data }
        if value.object != nil {
            value["times"] = nil
            value["note"] = nil
        }
        return Data(" ".utf8) + value.data
    }

    static func hash(_ data: Data) -> String { data.base64EncodedString() }

    mutating func look(at time: Double = 0) {
        desk.look(lists.mapValues { SyncDesk.Here(data: $0, hash: Self.hash($0)) }, at: Date(timeIntervalSinceReferenceDate: time)) { _ in true }
    }

    mutating func fetch(_ server: Server, saved: [String: String] = [:]) {
        let came = Dictionary(uniqueKeysWithValues: desk.book.wanted(server.list).map { ($0, server.parts[$0]!) })
        desk.adopt(came, saved: saved, hash: Self.hash)
        for name in desk.take(server.list, came) {
            lists[name] = desk.book[name].map(Self.own)
            desk.took(name, lists[name].map(Self.hash))
        }
        desk.number = server.number
    }

    /// True: something was sent.
    @discardableResult
    mutating func sync(_ server: inout Server, at time: Double = 0) -> Bool {
        look(at: time)
        fetch(server)
        let all = desk.book.toSend
        guard !all.isEmpty, let number = server.save(all) else { return false }
        desk.sent(all, number: number)
        return true
    }
}

private struct Server {
    var number = 0
    var parts: [String: (data: Data, number: Int)] = [:]
    var list: [String: Int] { parts.mapValues(\.number) }

    mutating func save(_ sends: [SyncBook.Send]) -> Int? {
        guard sends.allSatisfy({ (parts[$0.name]?.number ?? 0) == $0.on }) else { return nil }
        number += 1
        for one in sends { parts[one.name] = one.data.map { ($0, number) } }
        return number
    }
}

private func json(_ text: String) -> Data { Data(text.utf8) }

@Suite("The iPhone's own lists") struct SyncDeskTests {
    private let list = #"{"name":"Walk","songs":[{"addedAt":5,"song":{"videoID":"a"}}]}"#

    @Test func writingItDifferentlyIsNoChange() {
        var server = Server()
        _ = server.save([.init(name: "playlist:1", data: json(#"{"name":"Walk","note":"new","songs":[],"times":{"name":3}}"#), on: 0)])
        var phone = Phone()
        let first = phone.sync(&server)
        let again = phone.sync(&server)
        #expect(!first && !again)
        #expect(server.number == 1)
        #expect(phone.lists.count == 1)
    }

    @Test func changesGoBothWays() {
        var server = Server(), one = Phone(), two = Phone()
        one.lists["playlist:1"] = json(list)
        one.sync(&server)
        two.sync(&server)
        #expect(SyncValue(two.lists["playlist:1"])?["name"]?.text == "Walk")
        one.lists["playlist:1"] = json(list.replacingOccurrences(of: "Walk", with: "Run"))
        two.lists["playlist:1"] = json(#"{"name":"Walk","songs":[{"addedAt":9,"song":{"videoID":"b"}},{"addedAt":5,"song":{"videoID":"a"}}]}"#)
        two.sync(&server, at: 10)
        one.sync(&server, at: 11)
        two.sync(&server, at: 12)
        for phone in [one, two] {
            let value = SyncValue(phone.lists["playlist:1"])
            #expect(value?["name"]?.text == "Run")
            #expect(value?["songs"]?.list?.count == 2)
        }
        let quiet = server.number
        one.sync(&server)
        two.sync(&server)
        #expect(server.number == quiet)
    }

    @Test func deletedInTheList() {
        var server = Server(), one = Phone(), two = Phone()
        one.lists = ["playlist:1": json(list), "liked": json("[]")]
        one.sync(&server)
        two.sync(&server)
        one.lists = [:]
        one.sync(&server)
        two.sync(&server)
        #expect(two.lists["playlist:1"] == nil)
        // A list like this is never deleted, only not there.
        #expect(server.parts["liked"] != nil)
    }

    /// What the lists never got, because it can't be read there, isn't gone.
    @Test func notTakenIsNotDeleted() {
        var server = Server()
        _ = server.save([.init(name: "playlist:1", data: json(list), on: 0)])
        var desk = SyncDesk()
        #expect(desk.take(server.list, ["playlist:1": server.parts["playlist:1"]!]) == ["playlist:1"])
        let changed = desk.look([:]) { _ in true }
        #expect(!changed)
        #expect(desk.book.toSend.isEmpty)
    }

    @Test func onlyWhatWasLookedAtCanBeGone() {
        var server = Server(), phone = Phone()
        phone.lists["playlist:1"] = json(list)
        phone.sync(&server)
        let changed = phone.desk.look([:]) { $0 != "playlist:1" }
        #expect(!changed)
    }

    // MARK: From a version that didn't sync

    /// Deleted and changed since the last save, and one that somebody else changed there.
    @Test func firstTime() {
        let other = #"{"name":"Other","songs":[]}"#
        var server = Server()
        _ = server.save([.init(name: "playlist:gone", data: json(list), on: 0), .init(name: "playlist:mine", data: json(list), on: 0),
                         .init(name: "playlist:theirs", data: json(other), on: 0), .init(name: "history", data: json(#"[{"videoID":"a","playCount":4,"lastPlayed":1}]"#), on: 0)])
        let saved = server.parts.mapValues { Phone.hash($0.data) }.merging(["playlist:theirs": "older"]) { $1 }
        var phone = Phone()
        phone.lists = ["playlist:mine": json(list.replacingOccurrences(of: "Walk", with: "Run")),
                       "history": json(#"[{"videoID":"a","playCount":6,"lastPlayed":2}]"#)]
        phone.look(at: 5)
        phone.fetch(server, saved: saved)
        let sends = phone.desk.book.toSend
        let number = server.save(sends)
        #expect(number != nil)
        #expect(server.parts["playlist:gone"] == nil)
        #expect(SyncValue(server.parts["playlist:mine"]?.data)?["name"]?.text == "Run")
        #expect(SyncValue(phone.lists["playlist:theirs"])?["name"]?.text == "Other")
        #expect(SyncValue(server.parts["history"]?.data)?.list?.first?["playCount"]?.double == 6)
    }

    /// Signed in new, with music here: nothing is deleted on either side.
    @Test func firstTimeWithoutASave() {
        var server = Server()
        _ = server.save([.init(name: "playlist:1", data: json(list), on: 0)])
        var phone = Phone()
        phone.lists = ["playlist:2": json(#"{"name":"Here","songs":[]}"#)]
        phone.sync(&server)
        #expect(Set(phone.lists.keys) == ["playlist:1", "playlist:2"])
        #expect(Set(server.parts.keys) == ["playlist:1", "playlist:2"])
    }

    @Test func someoneSavedInBetween() {
        var server = Server(), phone = Phone()
        phone.lists["playlist:1"] = json(list)
        phone.look()
        phone.fetch(server)
        _ = server.save([.init(name: "liked", data: json("[]"), on: 0)])
        let all = phone.desk.book.toSend
        let number = server.save(all)
        phone.desk.sent(all, number: number ?? 0)
        #expect(phone.desk.number == nil)
    }

    @Test func aLostLogComesBack() {
        #expect(SyncPlays.lost(from: "c\n", own: ["a\nb\n", "c\n"]) == ["a", "b"])
        #expect(SyncPlays.lost(from: "a\nb\nc\n", own: ["a\nb\n"]).isEmpty)
    }
}
