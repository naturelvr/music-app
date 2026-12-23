import Foundation

/// The direct way to a song's audio link (0.29.0): one request to YouTube's player endpoint as the
/// visionOS client, the client YouTubeKit's links nearly always came from. Its links need no player
/// script and carry no ad wait. This file only builds the requests and reads the answers.
enum DirectLink {
    struct Audio: Equatable, Sendable {
        let url: URL
        let codec: String
        let itag: Int
        /// Bits per second, if known.
        let bitrate: Int?
        /// Last byte of the index of the song's pieces, near the start of the file.
        let indexEnd: Int?
        /// dB above the level YouTube plays everything at (0.44.0). Below 0: quieter.
        var loudness: Double?
    }

    enum Answer: Equatable, Sendable {
        case audio(Audio)
        /// YouTube asks to confirm this isn't a bot: the visitor ID is missing, old or not trusted.
        case botCheck(String)
        /// YouTube says this song can't be played (unavailable, private, age-restricted).
        case notPlayable(String)
        /// YouTube said OK, or something unreadable, but there is no link to use as it is.
        case noLink(String)
    }

    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
    /// Headers of both requests, without the visitor ID.
    static let headers = [
        "Content-Type": "application/json",
        "User-Agent": userAgent,
        "X-Youtube-Client-Name": "101",
        "X-Youtube-Client-Version": "1.02",
        "Origin": "https://www.youtube.com",
        "Accept-Language": "en-US,en",
    ]

    private static var context: [String: Any] {
        ["client": [
            "clientName": "VISIONOS",
            "clientVersion": "1.02",
            "deviceMake": "Apple",
            "deviceModel": "RealityDevice17,1",
            "osName": "visionOS",
            "osVersion": "26.5.23O471",
            "hl": "en",
        ]]
    }

    // MARK: Requests

    static func visitorBody() throws -> Data {
        try JSONSerialization.data(withJSONObject: ["context": context])
    }

    static func playerBody(videoID: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "context": context,
            "videoId": videoID,
            "contentCheckOk": true,
            "racyCheckOk": true,
        ])
    }

    // MARK: Answers

    static func visitorID(from data: Data) -> String? {
        let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let id = (root?["responseContext"] as? [String: Any])?["visitorData"] as? String
        return id?.isEmpty == false ? id : nil
    }

    static func answer(from data: Data, videoID: String) -> Answer {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let playability = root["playabilityStatus"] as? [String: Any] else {
            return .noLink("unreadable answer")
        }
        let status = playability["status"] as? String ?? "no status"
        guard status == "OK" else {
            let reason = playability["reason"] as? String ?? status
            // "Sign in to confirm you’re not a bot": the apostrophe varies, these words don't.
            return reason.lowercased().contains("not a bot") ? .botCheck(reason) : .notPlayable("\(status): \(reason)")
        }
        guard (root["videoDetails"] as? [String: Any])?["videoId"] as? String == videoID else {
            return .noLink("answer is for another video")
        }
        // Links of an answer with a preroll ad fail until the ad could have been skipped.
        guard !hasPrerollAd(root) else { return .noLink("preroll ad") }

        let formats = (root["streamingData"] as? [String: Any])?["adaptiveFormats"] as? [[String: Any]] ?? []
        let usable = formats.filter(isOriginal).compactMap { format in
            audio(from: format).map { (audio: $0, compressed: format["isDrc"] as? Bool ?? false) }
        }
        // The normal version before the one with a compressed volume range, then the higher bitrate.
        let best = usable.max { a, b in
            if a.compressed != b.compressed { return a.compressed }
            return (a.audio.bitrate ?? 0) < (b.audio.bitrate ?? 0)
        }
        guard var audio = best?.audio else { return .noLink("no usable m4a link in \(formats.count) formats") }
        audio.loudness = audio.loudness ?? loudness(of: root)
        return .audio(audio)
    }

    /// The song's level when the format doesn't say it.
    private static func loudness(of root: [String: Any]) -> Double? {
        let config = (root["playerConfig"] as? [String: Any])?["audioConfig"] as? [String: Any]
        if let loudness = number(config?["loudnessDb"]) { return loudness }
        guard let level = number(config?["trackAbsoluteLoudnessLkfs"]),
              let target = number(config?["loudnessTargetLkfs"]) else { return nil }
        return level - target
    }

    private static func number(_ value: Any?) -> Double? {
        value as? Double ?? (value as? Int).map(Double.init)
    }

    private static func audio(from format: [String: Any]) -> Audio? {
        guard let mime = format["mimeType"] as? String, mime.hasPrefix("audio/mp4"), mime.contains("mp4a"),
              (format["drmFamilies"] as? [String] ?? []).isEmpty,
              let itag = format["itag"] as? Int,
              // Links that need the player script have `signatureCipher` instead of `url`, or an `n` parameter.
              let url = (format["url"] as? String).flatMap(URL.init(string:)), url.scheme == "https",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              !items.contains(where: { $0.name == "n" }) else { return nil }
        let codec = mime.split(separator: "\"").dropFirst().first.map(String.init) ?? "mp4a"
        // YouTube writes byte positions as text.
        let indexEnd = ((format["indexRange"] as? [String: Any])?["end"] as? String).flatMap(Int.init)
        return Audio(url: url, codec: codec, itag: itag,
                     bitrate: format["averageBitrate"] as? Int ?? format["bitrate"] as? Int, indexEnd: indexEnd,
                     loudness: number(format["loudnessDb"]))
    }

    /// False for dubbed audio tracks.
    private static func isOriginal(_ format: [String: Any]) -> Bool {
        guard let track = format["audioTrack"] as? [String: Any] else { return true }
        return (track["displayName"] as? String)?.lowercased().hasSuffix("original") ?? false
    }

    private static func hasPrerollAd(_ root: [String: Any]) -> Bool {
        let slots = root["adSlots"] as? [[String: Any]] ?? []
        let beforeContent = slots.contains { slot in
            let metadata = (slot["adSlotRenderer"] as? [String: Any])?["adSlotMetadata"] as? [String: Any]
            return metadata?["triggerEvent"] as? String == "SLOT_TRIGGER_EVENT_BEFORE_CONTENT"
        }
        let placements = root["adPlacements"] as? [[String: Any]] ?? []
        return beforeContent || placements.contains { placement in
            let config = (placement["adPlacementRenderer"] as? [String: Any])?["config"] as? [String: Any]
            let kind = (config?["adPlacementConfig"] as? [String: Any])?["kind"] as? String
            return kind == "AD_PLACEMENT_KIND_START"
        }
    }
}
