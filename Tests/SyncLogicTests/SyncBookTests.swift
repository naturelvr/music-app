import Foundation
import Testing
@testable import SyncLogic

/// Always the same "random" numbers for one seed.
private struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// As `Server/sync.sql`: all or none, and only on the version that is there.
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

@Suite("Several devices") struct SyncBookTests {
    private func sync(_ book: inout SyncBook, _ server: inout Server, meanwhile: (inout SyncBook) -> Void = { _ in }) {
        while true {
            let list = server.list
            let came = Dictionary(uniqueKeysWithValues: book.wanted(list).map { ($0, server.parts[$0]!) })
            book.take(list, came)
            let sends = book.toSend
            if sends.isEmpty { return }
            guard let number = server.save(sends) else { continue }
            meanwhile(&book)
            book.sent(sends, number: number)
            return
        }
    }

    @Test func changedWhileItWasSent() {
        var server = Server(), book = SyncBook()
        book.change("profile", to: Data(#"{"name":"A"}"#.utf8))
        sync(&book, &server) { $0.change("profile", to: Data(#"{"name":"B"}"#.utf8)) }
        #expect(book.hasChanges)
        sync(&book, &server)
        #expect(!book.hasChanges)
        #expect(SyncValue(server.parts["profile"]?.data)?["name"] == .text("B"))
    }

    @Test func changedBackSendsNothing() {
        var server = Server(), book = SyncBook()
        let one = Data(#"[{"videoID":"a","likedAt":1}]"#.utf8)
        book.change("liked", to: one)
        sync(&book, &server)
        book.change("liked", to: Data("[]".utf8))
        #expect(book.hasChanges)
        book.change("liked", to: one)
        #expect(!book.hasChanges)
        book.change("playlist:1", to: Data("{}".utf8))
        book.change("playlist:1", to: nil)
        #expect(!book.hasChanges && book.names == ["liked"])
    }

    @Test func photoOfADeletedPlaylistGoes() {
        var server = Server(), a = SyncBook(), b = SyncBook()
        a.change("playlist:1", to: Data(#"{"name":"P","songs":[]}"#.utf8))
        sync(&a, &server)
        sync(&b, &server)
        a.change("playlist:1", to: nil)
        sync(&a, &server)
        b.change("cover:1", to: Data([1, 2]))
        sync(&b, &server)
        sync(&a, &server)
        #expect(server.parts.isEmpty && b.names.isEmpty && a.names.isEmpty)
    }

    /// Three devices change everything at random, often without a connection. In the end all have the same, nothing anybody
    /// added is lost, nothing anybody took away is back, and no play is lost or counted twice.
    @Test(arguments: 0..<300) func manyDevices(seed: UInt64) {
        var dice = Dice(state: seed), server = Server()
        var devices = Array(repeating: SyncBook(), count: 3)
        var clock = 1000.0, next = 0
        var added: [String: Set<String>] = [:], removed: [String: Set<String>] = [:], plays: [String: Int] = [:]
        var playlists: Set<String> = [], deleted: Set<String> = []

        func items(_ data: Data?, _ key: String?) -> [SyncValue] {
            let value = SyncValue(data)
            return (key.map { value?[$0] } ?? value)?.list ?? []
        }
        func songs(_ data: Data?) -> [String] { items(data, "songs").compactMap { $0["song"]?["videoID"]?.text } }

        for _ in 0..<80 {
            let d = Int.random(in: 0..<3, using: &dice)
            clock += 1
            let now = Date(timeIntervalSinceReferenceDate: clock)
            switch Int.random(in: 0..<10, using: &dice) {
            case 0, 1:
                next += 1
                let new = SyncValue.object(["videoID": .text("s\(next)"), "likedAt": .number(clock)])
                devices[d].change("liked", to: SyncValue.list([new] + items(devices[d]["liked"], nil)).data, at: now)
                added["liked", default: []].insert("s\(next)")
            case 2:
                var list = items(devices[d]["liked"], nil)
                guard let gone = list.indices.randomElement(using: &dice) else { continue }
                removed["liked", default: []].insert(list.remove(at: gone)["videoID"]!.text!)
                devices[d].change("liked", to: SyncValue.list(list).data, at: now)
            case 3:
                next += 1
                let name = "playlist:\(next)"
                devices[d].change(name, to: SyncValue.object(["name": .text("P"), "songs": .list([])]).data, at: now)
                playlists.insert(name)
            case 4, 5, 6:
                guard let name = devices[d].names.filter({ $0.hasPrefix("playlist:") }).randomElement(using: &dice) else { continue }
                var part = SyncValue(devices[d][name])!
                var list = part["songs"]!.list!
                switch Int.random(in: 0..<8, using: &dice) {
                case 0...3:
                    next += 1
                    list.insert(.object(["addedAt": .number(clock), "song": .object(["videoID": .text("s\(next)")])]), at: Int.random(in: 0...list.count, using: &dice))
                    added[name, default: []].insert("s\(next)")
                case 4:
                    guard let gone = list.indices.randomElement(using: &dice) else { continue }
                    removed[name, default: []].insert(list.remove(at: gone)["song"]!["videoID"]!.text!)
                case 5: list.shuffle(using: &dice)
                case 6: part["name"] = .text("P\(clock)")
                default:
                    devices[d].change(name, to: nil, at: now)
                    deleted.insert(name)
                    continue
                }
                part["songs"] = .list(list)
                devices[d].change(name, to: part.data, at: now)
            case 7:
                let song = "h\(Int.random(in: 0..<5, using: &dice))"
                var list = items(devices[d]["history"], nil)
                let old = list.firstIndex { $0["videoID"]?.text == song }.map { list.remove(at: $0) }
                let count = Int(old?["playCount"]?.double ?? 0) + 1
                list.insert(.object(["videoID": .text(song), "playCount": .whole(count), "lastPlayed": .number(clock)]), at: 0)
                // Two devices that never had anything in common can't know whose plays are whose.
                guard server.parts["history"] == nil || devices[d].parts["history"] != nil else { continue }
                guard server.parts["history"] != nil || devices.allSatisfy({ $0.parts["history"] == nil }) || devices[d].parts["history"] != nil else { continue }
                devices[d].change("history", to: SyncValue.list(list).data, at: now)
                plays[song, default: 0] += 1
            default:
                sync(&devices[d], &server)
            }
        }
        for _ in 0..<2 { for d in 0..<3 { sync(&devices[d], &server) } }

        for device in devices {
            #expect(!device.hasChanges)
            #expect(device.names == server.parts.keys.sorted())
            for name in device.names { #expect(device[name] == server.parts[name]?.data) }
        }
        let first = devices[0]
        #expect(Set(first.names.filter { $0.hasPrefix("playlist:") }) == playlists.subtracting(deleted))
        #expect(Set(items(first["liked"], nil).compactMap { $0["videoID"]?.text }) == (added["liked"] ?? []).subtracting(removed["liked"] ?? []))
        for name in playlists.subtracting(deleted) {
            let here = songs(first[name])
            #expect(here.count == Set(here).count)
            #expect(Set(here) == (added[name] ?? []).subtracting(removed[name] ?? []))
        }
        let counts = Dictionary(uniqueKeysWithValues: items(first["history"], nil).map { ($0["videoID"]!.text!, Int($0["playCount"]!.double!)) })
        #expect(counts == plays)
    }
}
