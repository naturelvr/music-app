import AVFoundation
import Combine
import CoreTelephony
import Foundation
import Network
import os

// Diagnostics for the time between "stream URL ready" and "sound".
// Observation only: nothing here changes how playback works.

enum NetworkProbe {
    /// One snapshot of the current network path; the monitor stops right after.
    static func describe() async -> String {
        await withCheckedContinuation { continuation in
            let monitor = NWPathMonitor()
            let resumed = OSAllocatedUnfairLock(initialState: false)
            monitor.pathUpdateHandler = { path in
                let first = resumed.withLock { done in
                    defer { done = true }
                    return !done
                }
                guard first else { return }
                monitor.cancel()
                continuation.resume(returning: describe(path))
            }
            monitor.start(queue: DispatchQueue(label: "network-probe"))
        }
    }

    private static func describe(_ path: NWPath) -> String {
        var parts: [String] = []
        if path.status != .satisfied { parts.append("offline") }
        if path.usesInterfaceType(.wifi) {
            parts.append("Wi-Fi")
        } else if path.usesInterfaceType(.cellular) {
            let radios = CTTelephonyNetworkInfo().serviceCurrentRadioAccessTechnology?.values.map {
                $0.replacingOccurrences(of: "CTRadioAccessTechnology", with: "")
            } ?? []
            parts.append("cellular" + (radios.isEmpty ? "" : " (\(radios.sorted().joined(separator: ", ")))"))
        } else if path.usesInterfaceType(.wiredEthernet) {
            parts.append("wired")
        } else {
            parts.append("other")
        }
        if path.isExpensive { parts.append("expensive") }
        if path.isConstrained { parts.append("Low Data Mode") }
        return parts.joined(separator: ", ")
    }
}

enum StreamURLInfo {
    /// What the stream URL says about itself: client, itag, size, duration, PO token.
    static func describe(_ url: URL) -> String {
        if url.isFileURL { return "saved on the phone" }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        var parts: [String] = []
        if let client = value("c") { parts.append("client \(client)") }
        if let itag = value("itag") { parts.append("itag \(itag)") }
        if let length = value("clen").flatMap(Int.init) { parts.append("\(length / 1024) KB") }
        if let duration = value("dur") { parts.append("\(duration) s") }
        parts.append(value("pot") == nil ? "no PO token" : "PO token")
        if value("ratebypass") != nil { parts.append("ratebypass") }
        if let host = url.host { parts.append(host) }
        return parts.joined(separator: " · ")
    }
}

/// What AVPlayer downloaded for one item, from its access and error logs. AVPlayer fetches
/// progressive audio with Range requests itself, so this adds no requests.
struct LinkTransfer: Sendable {
    var bytes: Int64 = 0
    var requests: Int = 0
    /// Last error AVPlayer logged, e.g. "HTTP 403 (…)"; nil if none.
    var lastError: String?
    /// The kind of address AVPlayer downloaded from, if it logged one.
    var serverFamily: IPFamily?
    /// AVPlayer's observed throughput, weighted by the bytes of each log event.
    /// (Its `transferDuration` stays 0 for progressive files; it is only filled for HLS.)
    private var weightedBits: Double = 0
    private var weightBytes: Double = 0

    var bytesPerSecond: Double? { weightBytes > 0 ? weightedBits / weightBytes / 8 : nil }

    @MainActor
    static func read(_ item: AVPlayerItem) -> LinkTransfer {
        var result = LinkTransfer()
        for event in item.accessLog()?.events ?? [] {
            if event.numberOfBytesTransferred > 0 { result.bytes += event.numberOfBytesTransferred }
            if event.numberOfMediaRequests > 0 { result.requests += event.numberOfMediaRequests }
            if event.observedBitrate > 0 {
                let weight = Double(max(event.numberOfBytesTransferred, 1))
                result.weightedBits += event.observedBitrate * weight
                result.weightBytes += weight
            }
        }
        if let error = item.errorLog()?.events.last {
            var text = "HTTP \(error.errorStatusCode)"
            if let comment = error.errorComment, !comment.isEmpty { text += " (\(comment))" }
            result.lastError = text
        }
        let address = item.accessLog()?.events.last?.serverAddress ?? item.errorLog()?.events.last?.serverAddress
        result.serverFamily = address.flatMap(IPFamily.init(address:))
        return result
    }
}

struct BufferSummary: Sendable {
    struct Event: Sendable {
        let ms: Double
        let label: String
    }

    let network: String
    let stream: String
    let events: [Event]
    let loadedSecondsAtPlay: Double?
    /// AVPlayer's idea of the length and its raw loaded ranges, to compare with the URL's `dur`.
    let itemDuration: String
    let loadedRanges: String
    let accessLog: String?
}

/// Records what AVPlayer does between play() and sound, in ms since the URL was ready.
@MainActor
final class BufferTrace {
    private let start: ContinuousClock.Instant
    private let network: String
    private let stream: String
    private var events: [BufferSummary.Event] = []
    private var observers: Set<AnyCancellable> = []
    private var sawLoadedRange = false

    init(start: ContinuousClock.Instant, item: AVPlayerItem, player: AVPlayer, network: String, stream: String) {
        self.start = start
        self.network = network
        self.stream = stream

        item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                MainActor.assumeIsolated {
                    switch status {
                    case .readyToPlay: self?.mark("item ready to play")
                    case .failed: self?.mark("item failed")
                    default: break
                    }
                }
            }
            .store(in: &observers)

        item.publisher(for: \.isPlaybackLikelyToKeepUp)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] likely in
                MainActor.assumeIsolated { if likely { self?.mark("likely to keep up") } }
            }
            .store(in: &observers)

        item.publisher(for: \.isPlaybackBufferFull)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] full in
                MainActor.assumeIsolated { if full { self?.mark("buffer full") } }
            }
            .store(in: &observers)

        item.publisher(for: \.loadedTimeRanges)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] ranges in
                MainActor.assumeIsolated {
                    guard let self, !self.sawLoadedRange, !ranges.isEmpty else { return }
                    self.sawLoadedRange = true
                    let seconds = ranges.map { $0.timeRangeValue.duration.seconds }.reduce(0, +)
                    self.mark(String(format: "first data loaded (%.1f s of audio)", seconds))
                }
            }
            .store(in: &observers)

        player.publisher(for: \.reasonForWaitingToPlay)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] reason in
                MainActor.assumeIsolated {
                    guard let reason else { return }
                    self?.mark("waiting: \(reason.rawValue.replacingOccurrences(of: "AVPlayerWaiting", with: ""))")
                }
            }
            .store(in: &observers)
    }

    func mark(_ label: String) {
        events.append(.init(ms: (ContinuousClock.now - start).milliseconds, label: label))
    }

    /// Call when sound starts. Stops observing.
    func finish(item: AVPlayerItem?) -> BufferSummary {
        mark("playing")
        observers.removeAll()

        var loaded: Double?
        var duration = "unknown"
        var ranges = "none"
        if let item {
            let seconds = item.duration.seconds
            duration = seconds.isFinite ? String(format: "%.1f s", seconds) : "indefinite"
            ranges = item.loadedTimeRanges
                .map(\.timeRangeValue)
                .map { String(format: "%.1f–%.1f", $0.start.seconds, $0.end.seconds) }
                .joined(separator: ", ")
        }
        if let item {
            let now = item.currentTime()
            loaded = item.loadedTimeRanges
                .map(\.timeRangeValue)
                .filter { $0.containsTime(now) || $0.start > now }
                .map { ($0.end - max($0.start, now)).seconds }
                .reduce(0, +)
        }

        var log: String?
        if let event = item?.accessLog()?.events.last {
            var parts: [String] = []
            if event.startupTime >= 0 { parts.append(String(format: "startup %.0f ms", event.startupTime * 1000)) }
            if event.numberOfBytesTransferred >= 0 { parts.append("\(event.numberOfBytesTransferred / 1024) KB transferred") }
            if event.transferDuration > 0 { parts.append(String(format: "in %.0f ms", event.transferDuration * 1000)) }
            if event.observedBitrate > 0 { parts.append(String(format: "observed %.0f kbit/s", event.observedBitrate / 1000)) }
            if event.indicatedBitrate > 0 { parts.append(String(format: "indicated %.0f kbit/s", event.indicatedBitrate / 1000)) }
            if event.numberOfMediaRequests >= 0 { parts.append("\(event.numberOfMediaRequests) media requests") }
            log = parts.isEmpty ? "no fields" : parts.joined(separator: ", ")
        }

        return BufferSummary(
            network: network,
            stream: stream,
            events: events,
            loadedSecondsAtPlay: loaded,
            itemDuration: duration,
            loadedRanges: ranges.isEmpty ? "none" : ranges,
            accessLog: log
        )
    }
}

/// Downloads the start of a stream twice, with and without a Range header,
/// to see time to first byte, speed, and whether open-ended requests are throttled.
/// Run it while paused so it doesn't compete with playback. Uses about 1 MB.
enum StreamProbe {
    private static let probeBytes = 512 * 1024

    static func run(_ url: URL) async -> String {
        let ranged = await measure(url, range: true)
        let openEnded = await measure(url, range: false)
        return "Range 0-512 KB: \(ranged)\nNo Range header: \(openEnded)"
    }

    private static func measure(_ url: URL, range: Bool) async -> String {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        if range { request.setValue("bytes=0-\(probeBytes - 1)", forHTTPHeaderField: "Range") }

        let clock = ContinuousClock()
        let start = clock.now
        do {
            let (bytes, response) = try await session.bytes(for: request)
            let headers = clock.now
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            var count = 0
            var firstByte: ContinuousClock.Instant?
            for try await _ in bytes {
                if firstByte == nil { firstByte = clock.now }
                count += 1
                if count >= probeBytes { break }
                if clock.now - start > .seconds(20) { break }
            }
            let end = clock.now
            let ttfb = ((firstByte ?? headers) - start).milliseconds
            let transfer = (end - (firstByte ?? headers)).milliseconds
            let speed = transfer > 0 ? Double(count) / 1024 / (transfer / 1000) : 0
            return String(format: "HTTP %d, first byte %.0f ms, %d KB in %.0f ms (%.0f KB/s)", status, ttfb, count / 1024, transfer, speed)
        } catch {
            return "failed: \(error.localizedDescription)"
        }
    }
}
