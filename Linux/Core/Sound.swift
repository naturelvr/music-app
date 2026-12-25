import CMpv
import Foundation

/// mpv's engine without a window. Holds the song that plays and the one after it, so there is no gap.
final class Sound: @unchecked Sendable {
    /// `entry`: the number `play` and `append` gave the song.
    enum Event: Sendable {
        case began(entry: Int64)
        /// Sound comes out, at the start of a song or after a jump.
        case plays
        case position(Double)
        case length(Double)
        /// Waits for the network in the middle of a song.
        case waits(Bool)
        case finished(entry: Int64)
        case failed(entry: Int64, refused: Bool, reason: String)
    }

    // mpv may be called from any thread.
    private let mpv: OpaquePointer

    private static let settings = [
        "vo": "null", "vid": "no", "audio-display": "no", "ytdl": "no", "load-scripts": "no", "terminal": "no", "idle": "yes",
        "audio-client-name": "Vela", "force-media-title": "Vela", "user-agent": DirectLink.userAgent, "network-timeout": "10",
        // The whole song is kept in memory (about 4 MB), nothing goes to the disk.
        "cache": "yes", "cache-on-disk": "no", "demuxer-max-bytes": "32MiB", "demuxer-max-back-bytes": "32MiB",
        "prefetch-playlist": "yes", "gapless-audio": "weak",
    ]

    init?(onEvent: @escaping @Sendable (Event) -> Void) {
        // mpv refuses to start with a comma as the decimal sign.
        setlocale(LC_NUMERIC, "C")
        guard let mpv = mpv_create() else { return nil }
        self.mpv = mpv
        for (name, value) in Self.settings { set(name, value) }
        // Only for trying things out: VELA_MPV="ao=null volume=0".
        for pair in (ProcessInfo.processInfo.environment["VELA_MPV"] ?? "").split(separator: " ") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2 { set(parts[0], parts[1]) }
        }
        guard mpv_initialize(mpv) >= 0 else {
            mpv_terminate_destroy(mpv)
            return nil
        }
        mpv_request_log_messages(mpv, "warn")
        mpv_observe_property(mpv, 0, "time-pos", MPV_FORMAT_DOUBLE)
        mpv_observe_property(mpv, 0, "duration", MPV_FORMAT_DOUBLE)
        mpv_observe_property(mpv, 0, "paused-for-cache", MPV_FORMAT_FLAG)
        Thread.detachNewThread { [self] in listen(onEvent) }
    }

    /// Instead of what plays now. Nil if mpv didn't take it.
    func play(_ link: LinkSource.Link, at seconds: Double = 0) -> Int64? { load(link, "replace", at: seconds) }
    /// After what plays now.
    func append(_ link: LinkSource.Link) -> Int64? { load(link, "append") }
    func next() { command("playlist-next", "force") }
    /// The song after the one that plays goes.
    func dropNext() { command("playlist-clear") }
    func stop() { command("stop") }
    func seek(to seconds: Double) { command("seek", String(seconds), "absolute+exact") }
    func setPaused(_ isPaused: Bool) { mpv_set_property_string(mpv, "pause", isPaused ? "yes" : "no") }
    /// Even volume: louder songs are turned down, by the iPhone app's rule. Counts for the songs that are loaded from now on.
    var isEven = true
    private func gain(_ link: LinkSource.Link) -> String {
        String(format: "%.2f", isEven ? 20 * log10(Double(EvenVolume.level(loudness: link.loudness))) : 0)
    }
    /// For the song that plays.
    func evenOut(_ link: LinkSource.Link) { mpv_set_property_string(mpv, "volume-gain", gain(link)) }
    /// 0...1
    func setVolume(_ level: Double) { mpv_set_property_string(mpv, "volume", String(level * 100)) }
    func quit() { command("quit") }

    // MARK: Outputs

    struct Output: Sendable {
        enum Kind: String { case automatic, laptop, headphones, speaker }
        /// mpv's name for it.
        let name: String
        let text: String
        let kind: Kind
        let isChosen: Bool
    }

    func setOutput(_ name: String) { mpv_set_property_string(mpv, "audio-device", name) }

    /// The laptop's outputs, first the choice to follow the laptop's own setting.
    func outputs() -> [Output] {
        let chosen = mpv_get_property_string(mpv, "audio-device").map { text in
            defer { mpv_free(text) }
            return String(cString: text)
        } ?? "auto"
        var list = mpv_node()
        guard mpv_get_property(mpv, "audio-device-list", MPV_FORMAT_NODE, &list) >= 0 else { return [] }
        defer { mpv_free_node_contents(&list) }
        guard list.format == MPV_FORMAT_NODE_ARRAY, let items = list.u.list?.pointee else { return [] }
        var devices: [(name: String, text: String)] = []
        for i in 0..<Int(items.num) {
            guard let fields = items.values[i].u.list?.pointee else { continue }
            var found: [String: String] = [:]
            for j in 0..<Int(fields.num) where fields.values[j].format == MPV_FORMAT_STRING {
                found[String(cString: fields.keys[j]!)] = String(cString: fields.values[j].u.string)
            }
            if let name = found["name"] { devices.append((name, found["description"] ?? name)) }
        }
        // The same outputs come once for every sound system; the first one that has any is mpv's own choice.
        let own = ["pipewire/", "pulse/"].map { start in devices.filter { $0.name.hasPrefix(start) } }.first { !$0.isEmpty } ?? []
        return [Output(name: "auto", text: "Automatic", kind: .automatic, isChosen: !own.contains { $0.name == chosen })]
            + own.map { device in
                let kind = Self.kind(of: device.name + device.text)
                return Output(name: device.name, text: kind == .laptop ? "This laptop" : Self.short(device.text), kind: kind, isChosen: device.name == chosen)
            }
    }

    private static func kind(of name: String) -> Output.Kind {
        let name = name.lowercased()
        if ["pods", "head", "buds", "ear"].contains(where: name.contains) { return .headphones }
        return name.contains("output.pci-") && !name.contains("hdmi") ? .laptop : .speaker
    }

    /// "EarPods Analog Stereo" is "EarPods".
    private static func short(_ text: String) -> String {
        for end in [" Analog Stereo", " Digital Stereo"] {
            if let range = text.range(of: end), range.lowerBound > text.startIndex { return String(text[..<range.lowerBound]) }
        }
        return text
    }

    private func set(_ name: String, _ value: String) {
        let answer = mpv_set_option_string(mpv, name, value)
        if answer < 0 { Log.write("mpv: \(name)=\(value): \(String(cString: mpv_error_string(answer)))") }
    }

    private func load(_ link: LinkSource.Link, _ how: String, at seconds: Double = 0) -> Int64? {
        var result = mpv_node()
        let start = seconds > 0 ? String(format: ",start=%.2f", seconds) : ""
        guard command("loadfile", link.url.absoluteString, how, "-1", "volume-gain=" + gain(link) + start, into: &result) else { return nil }
        defer { mpv_free_node_contents(&result) }
        guard result.format == MPV_FORMAT_NODE_MAP, let list = result.u.list?.pointee else { return nil }
        for i in 0..<Int(list.num) where String(cString: list.keys[i]!) == "playlist_entry_id" { return list.values[i].u.int64 }
        return nil
    }

    private func command(_ words: String...) {
        var result = mpv_node()
        if run(words, into: &result) { mpv_free_node_contents(&result) }
    }

    private func command(_ words: String..., into result: inout mpv_node) -> Bool { run(words, into: &result) }

    private func run(_ words: [String], into result: inout mpv_node) -> Bool {
        let copies = words.map { strdup($0) }
        defer { copies.forEach { free($0) } }
        var list = copies.map { UnsafePointer<CChar>($0) } + [nil]
        let answer = mpv_command_ret(mpv, &list, &result)
        if answer < 0 { Log.write("mpv: \(words[0]): \(String(cString: mpv_error_string(answer)))") }
        return answer >= 0
    }

    private func listen(_ onEvent: (Event) -> Void) {
        /// What mpv last complained about; says whether YouTube refused the link.
        var complaint = ""
        while true {
            let event = mpv_wait_event(mpv, -1).pointee
            switch event.event_id {
            case MPV_EVENT_SHUTDOWN:
                mpv_terminate_destroy(mpv)
                return
            case MPV_EVENT_START_FILE:
                complaint = ""
                onEvent(.began(entry: event.data.load(as: mpv_event_start_file.self).playlist_entry_id))
            case MPV_EVENT_PLAYBACK_RESTART:
                onEvent(.plays)
            case MPV_EVENT_END_FILE:
                let end = event.data.load(as: mpv_event_end_file.self)
                if end.reason == MPV_END_FILE_REASON_EOF {
                    onEvent(.finished(entry: end.playlist_entry_id))
                } else if end.reason == MPV_END_FILE_REASON_ERROR {
                    let reason = String(cString: mpv_error_string(end.error)) + (complaint.isEmpty ? "" : ", " + complaint)
                    onEvent(.failed(entry: end.playlist_entry_id, refused: complaint.contains("403"), reason: reason))
                }
            case MPV_EVENT_PROPERTY_CHANGE:
                let property = event.data.load(as: mpv_event_property.self)
                guard let data = property.data else { break }
                switch String(cString: property.name) {
                case "time-pos": onEvent(.position(data.load(as: Double.self)))
                case "duration": onEvent(.length(data.load(as: Double.self)))
                default: onEvent(.waits(data.load(as: Int32.self) != 0))
                }
            case MPV_EVENT_LOG_MESSAGE:
                let line = event.data.load(as: mpv_event_log_message.self)
                let text = String(cString: line.text).trimmingCharacters(in: .whitespacesAndNewlines)
                Log.write("mpv: \(text.prefix(200))")
                if !complaint.contains("403") { complaint = text }
            default: break
            }
        }
    }
}
