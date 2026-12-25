import Foundation
import Testing
@testable import SyncLogic

/// The rules change with each call, which `#expect` can't take from a value.
private final class Device {
    private var rules: PlayingDevice
    init(_ me: String) { rules = PlayingDevice(me: me) }
    var started: Int { rules.started }
    var starter: String { rules.starter }
    var other: String? { rules.other }
    func start(now: Date) { rules.start(now: now) }
    func leave() { rules.leave() }
    func heard(from device: String, started: Int, isPlaying: Bool, rested: Double?, whilePlaying: Bool) -> PlayingDevice.Answer {
        rules.heard(from: device, started: started, isPlaying: isPlaying, rested: rested, whilePlaying: whilePlaying)
    }
    func stored(by device: String, started: Int, whilePlaying: Bool) -> Bool { rules.stored(by: device, started: started, whilePlaying: whilePlaying) }
}

struct PlayingDeviceTests {
    let now = Date(timeIntervalSince1970: 1000)

    @Test func aPressIsAboveEverythingKnown() {
        let a = Device( "a")
        a.start(now: now)
        #expect(a.started == 1_000_000)
        a.start(now: now)
        #expect(a.started == 1_000_001)
        // Another device's clock is far ahead.
        #expect(a.heard(from: "b", started: 9_000_000, isPlaying: true, rested: nil, whilePlaying: true) == .follow)
        a.start(now: now)
        #expect(a.started == 9_000_001 && a.other == nil && a.starter == "a")
    }

    @Test func theLastOneStartedWins() {
        let a = Device( "a"), b = Device( "b")
        a.start(now: now)
        b.start(now: now.addingTimeInterval(5))
        #expect(b.heard(from: "a", started: a.started, isPlaying: true, rested: nil, whilePlaying: true) == .object)
        #expect(a.heard(from: "b", started: b.started, isPlaying: true, rested: nil, whilePlaying: true) == .follow)
        #expect(a.other == "b" && b.other == nil)
    }

    @Test func pressedInTheSameMomentOnlyOneGoesOn() {
        let a = Device( "a"), b = Device( "b")
        a.start(now: now)
        b.start(now: now)
        let toB = b.heard(from: "a", started: a.started, isPlaying: true, rested: nil, whilePlaying: true)
        let toA = a.heard(from: "b", started: b.started, isPlaying: true, rested: nil, whilePlaying: true)
        #expect([toA, toB] == [.follow, .object])
    }

    @Test func whoPlaysIsFollowedByWhoDoesnt() {
        let a = Device( "a")
        a.start(now: now)
        #expect(a.heard(from: "b", started: 5, isPlaying: false, rested: 3, whilePlaying: false) == .nothing)
        #expect(a.heard(from: "b", started: 5, isPlaying: true, rested: nil, whilePlaying: false) == .follow)
        #expect(a.other == "b")
    }

    @Test func afterTenMinutesPlayIsHere() {
        let a = Device( "a")
        #expect(a.heard(from: "b", started: 5, isPlaying: false, rested: 599, whilePlaying: false) == .follow)
        #expect(a.other == "b")
        #expect(a.heard(from: "b", started: 5, isPlaying: false, rested: 601, whilePlaying: false) == .follow)
        #expect(a.other == nil)
        // It goes on by itself there.
        #expect(a.heard(from: "b", started: 6, isPlaying: true, rested: nil, whilePlaying: false) == .follow)
        #expect(a.other == "b")
    }

    @Test func aLostDeviceIsFollowedAgain() {
        let a = Device( "a")
        _ = a.heard(from: "b", started: 5, isPlaying: true, rested: nil, whilePlaying: false)
        a.leave()
        #expect(a.other == nil)
        #expect(a.heard(from: "b", started: 5, isPlaying: true, rested: nil, whilePlaying: false) == .follow)
        a.leave()
        a.start(now: now)
        #expect(a.heard(from: "b", started: 5, isPlaying: true, rested: nil, whilePlaying: true) == .object)
    }

    @Test func aThirdDeviceDoesntDisturb() {
        let a = Device( "a")
        _ = a.heard(from: "c", started: 9, isPlaying: true, rested: nil, whilePlaying: false)
        #expect(a.heard(from: "b", started: 5, isPlaying: true, rested: nil, whilePlaying: false) == .nothing)
        #expect(a.other == "c")
    }

    @Test func theServersQueueOnlyWhenNewer() {
        let a = Device( "a")
        #expect(a.stored(by: "b", started: 5, whilePlaying: false))
        #expect(!a.stored(by: "b", started: 5, whilePlaying: false))
        #expect(!a.stored(by: "b", started: 6, whilePlaying: true))
        _ = a.heard(from: "b", started: 7, isPlaying: true, rested: nil, whilePlaying: false)
        #expect(!a.stored(by: "c", started: 8, whilePlaying: false))
    }

    @Test func piecesAreWholeTogether() {
        let text = String(repeating: "abc", count: 120_000), pieces = DeviceTalk.pieces(of: text)
        #expect(pieces.count == 3 && pieces.joined() == text)
        #expect(DeviceTalk.pieces(of: "") == [""])
    }

    @Test func aQueueComesBackAsItWas() throws {
        let id = UUID()
        let queue = SharedQueue(entries: [.init(id: id, song: "x", source: .userAdded, isPicked: true)], original: [id], isList: true,
                                isShuffled: true, repeats: .one, seed: nil)
        let back = try JSONDecoder().decode(SharedQueue<String>.self, from: JSONEncoder().encode(queue))
        #expect(back.entries[0].id == id && back.entries[0].source == .userAdded && back.original == [id] && back.repeats == .one)
    }
}
