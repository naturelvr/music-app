import Foundation
import Testing
@testable import StreamLogic

struct DirectLinkTests {
    private func format(itag: Int = 140, mime: String = "audio/mp4; codecs=\"mp4a.40.2\"", bitrate: Int = 129_000,
                        url: String? = "https://r1.googlevideo.com/videoplayback?expire=1&itag=140&fn=a",
                        extra: [String: Any] = [:]) -> [String: Any] {
        var format: [String: Any] = ["itag": itag, "mimeType": mime, "averageBitrate": bitrate]
        format["url"] = url
        return format.merging(extra) { $1 }
    }

    private func answer(_ formats: [[String: Any]], status: String = "OK", reason: String? = nil,
                        id: String = "song", extra: [String: Any] = [:]) throws -> DirectLink.Answer {
        var playability: [String: Any] = ["status": status]
        playability["reason"] = reason
        let root: [String: Any] = [
            "playabilityStatus": playability,
            "videoDetails": ["videoId": id],
            "streamingData": ["adaptiveFormats": formats],
        ]
        let data = try JSONSerialization.data(withJSONObject: root.merging(extra) { $1 })
        return DirectLink.answer(from: data, videoID: "song")
    }

    private func itag(_ answer: DirectLink.Answer) -> Int? {
        if case let .audio(audio) = answer { return audio.itag }
        return nil
    }

    private func isNoLink(_ answer: DirectLink.Answer) -> Bool {
        if case .noLink = answer { return true }
        return false
    }

    @Test func picksTheBestM4A() throws {
        let result = try answer([
            format(itag: 139, bitrate: 48_000),
            format(itag: 251, mime: "audio/webm; codecs=\"opus\"", bitrate: 160_000),
            format(itag: 140, bitrate: 129_000),
            format(itag: 137, mime: "video/mp4; codecs=\"avc1.640028\"", bitrate: 4_000_000),
        ])
        guard case let .audio(audio) = result else { Issue.record("no audio: \(result)"); return }
        #expect(audio.itag == 140)
        #expect(audio.codec == "mp4a.40.2")
        #expect(audio.bitrate == 129_000)
        #expect(audio.indexEnd == nil)
    }

    @Test func readsWhereTheIndexEnds() throws {
        let result = try answer([format(extra: ["indexRange": ["start": "632", "end": "991"]])])
        guard case let .audio(audio) = result else { Issue.record("no audio: \(result)"); return }
        #expect(audio.indexEnd == 991)
    }

    private func loudness(_ answer: DirectLink.Answer) -> Double? {
        if case let .audio(audio) = answer { return audio.loudness }
        return nil
    }

    @Test func readsTheLoudness() throws {
        let config = { (audio: [String: Any]) in ["playerConfig": ["audioConfig": audio]] as [String: Any] }
        // The chosen format's own value first, then the song's, then its level against the target.
        let own = try loudness(answer([format(extra: ["loudnessDb": 3.25])], extra: config(["loudnessDb": 9.5])))
        #expect(own == 3.25)
        #expect(try loudness(answer([format()], extra: config(["loudnessDb": -4.5]))) == -4.5)
        let measured = try loudness(answer([format()], extra: config(["trackAbsoluteLoudnessLkfs": -13.5, "loudnessTargetLkfs": -14])))
        #expect(measured == 0.5)
        #expect(try loudness(answer([format()])) == nil)
        #expect(try loudness(answer([format()], extra: config(["loudnessTargetLkfs": -14]))) == nil)
    }

    @Test func prefersNormalVolumeRangeAndOriginalLanguage() throws {
        #expect(itag(try answer([
            format(itag: 1, bitrate: 130_000, extra: ["isDrc": true]),
            format(itag: 2, bitrate: 129_000),
            format(itag: 3, bitrate: 200_000, extra: ["audioTrack": ["displayName": "Spanish"]]),
        ])) == 2)
        #expect(itag(try answer([format(itag: 4, extra: ["audioTrack": ["displayName": "English original"]])])) == 4)
    }

    @Test func leavesLinksThatNeedThePlayerScript() throws {
        #expect(isNoLink(try answer([format(url: nil, extra: ["signatureCipher": "s=x"])])))
        #expect(isNoLink(try answer([format(url: "https://r1.googlevideo.com/videoplayback?itag=140&n=abc")])))
        #expect(isNoLink(try answer([format(extra: ["drmFamilies": ["FAIRPLAY"]])])))
        #expect(isNoLink(try answer([])))
    }

    @Test func tellsBotChecksFromUnavailableSongs() throws {
        #expect(try answer([], status: "LOGIN_REQUIRED", reason: "Sign in to confirm you’re not a bot")
            == .botCheck("Sign in to confirm you’re not a bot"))
        #expect(try answer([], status: "LOGIN_REQUIRED", reason: "Sign in to confirm your age")
            == .notPlayable("LOGIN_REQUIRED: Sign in to confirm your age"))
        #expect(try answer([], status: "UNPLAYABLE") == .notPlayable("UNPLAYABLE: UNPLAYABLE"))
    }

    @Test func refusesAnotherVideoAndPrerollAds() throws {
        #expect(isNoLink(try answer([format()], id: "other")))
        func placement(_ kind: String) -> [String: Any] {
            ["adPlacements": [["adPlacementRenderer": ["config": ["adPlacementConfig": ["kind": kind]]]]]]
        }
        #expect(isNoLink(try answer([format()], extra: placement("AD_PLACEMENT_KIND_START"))))
        #expect(itag(try answer([format()], extra: placement("AD_PLACEMENT_KIND_END"))) == 140)
        #expect(isNoLink(try answer([format()], extra: ["adSlots": [["adSlotRenderer": ["adSlotMetadata":
            ["triggerEvent": "SLOT_TRIGGER_EVENT_BEFORE_CONTENT"]]]]])))
    }

    @Test func survivesUnreadableAnswers() {
        #expect(DirectLink.answer(from: Data("<html>".utf8), videoID: "song") == .noLink("unreadable answer"))
        #expect(DirectLink.visitorID(from: Data("[]".utf8)) == nil)
        #expect(DirectLink.visitorID(from: Data(#"{"responseContext":{"visitorData":""}}"#.utf8)) == nil)
        #expect(DirectLink.visitorID(from: Data(#"{"responseContext":{"visitorData":"Cgt%3D"}}"#.utf8)) == "Cgt%3D")
    }

    @Test func gatePausesAfterThreeFailuresInARow() {
        let now = Date(timeIntervalSince1970: 0)
        var gate = DirectLinkGate()
        gate.failed(at: now)
        gate.failed(at: now)
        #expect(gate.isOpen(at: now))
        gate.played()
        gate.failed(at: now)
        gate.failed(at: now)
        #expect(gate.isOpen(at: now))
        gate.failed(at: now)
        #expect(!gate.isOpen(at: now))
        #expect(!gate.isOpen(at: now.addingTimeInterval(DirectLinkGate.pause - 1)))
        #expect(gate.isOpen(at: now.addingTimeInterval(DirectLinkGate.pause)))
    }
}
