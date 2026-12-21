import SwiftUI
import UIKit

/// Hidden screen: long-press the "N" profile button on Home.
struct DebugView: View {
    let metrics: Metrics
    let player: Player
    let playlists: Playlists
    let recommendations: PlaylistRecommendations
    /// 0.21.0: Recently played moved here from Home (later: a Settings page).
    let history: PlayHistory
    @State private var memory = MemoryProbe.read()
    /// The phase 1 test song ("Les"), also the Now Playing test song.
    @State private var videoID = NowPlayingValues.TestSong.videoID
    @State private var probing = false
    @AppStorage(DriftDiagnostics.overlayKey) private var showDriftDiagnostics = false
    @AppStorage(DockStyle.customKey) private var customDock = false
    @State private var playLogCount: Int?
    // Queue glass (0.14.1, temporary): live controls for the Queue sheet's glass.
    @AppStorage(QueueValues.Sheet.glassClearKey) private var glassClear = QueueValues.Sheet.glassClearDefault
    @AppStorage(QueueValues.Sheet.fillPercentKey) private var glassFill = QueueValues.Sheet.fillPercentDefault
    @AppStorage(QueueValues.Sheet.dimPercentKey) private var glassDim = QueueValues.Sheet.dimPercentDefault
    @AppStorage(QueueValues.Sheet.scrimPercentKey) private var glassScrim = QueueValues.Sheet.scrimPercentDefault
    @Environment(\.dismiss) private var dismiss
    /// Accent hex field (0.15.0): applied on Return / "Apply"; an invalid hex is ignored.
    @State private var accentField = AppAccent.shared.hex
    @State private var accentRejected = false
    @State private var confirmClear = false

    /// Newest first: title, artist, plays and when last played. Tap plays it (and its radio).
    private var recentlyPlayed: some View {
        Section {
            if history.entries.isEmpty {
                Text("Nothing played yet").foregroundStyle(.secondary)
            }
            ForEach(history.entries.prefix(HomeValues.RecentlyPlayed.maxItems), id: \.videoID) { entry in
                Button {
                    player.playSingle(entry.song, context: QueueContext.recentlyPlayed)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        CoverArt(url: entry.artworkURL, size: 40)
                            .clipShape(.rect(cornerRadius: 4))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title).lineLimit(1)
                            Text(entry.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(entry.playCount)×").font(.body.monospacedDigit())
                            Text(entry.lastPlayed, format: .relative(presentation: .named))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .foregroundStyle(.primary)
            }
        } header: {
            Text("Recently played")
        } footer: {
            Text("\(history.entries.count) songs in the play history (newest \(HomeValues.RecentlyPlayed.maxItems) shown). A play counts at the song's first sound; Search taps count at the tap. Play log (every play, 0.23.0): \(playLogCount.map(String.init) ?? "…") plays.")
        }
        .task { playLogCount = await history.log.count() }
    }

    private var queueGlassLine: String {
        "Queue glass: style \(glassClear ? "clear" : "regular"), white fill \(glassFill)%, black dim \(glassDim)%, scrim \(glassScrim)%"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Video ID", text: $videoID)
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Play this ID") {
                        player.play(videoID: videoID)
                        dismiss()
                    }
                    .disabled(videoID.trimmingCharacters(in: .whitespaces).isEmpty)
                } header: { Text("Play by ID") }

                recentlyPlayed

                Section {
                    HStack {
                        Text("#")
                        TextField("7FA8E0", text: $accentField)
                            .font(.body.monospaced())
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit(applyAccent)
                        AppAccent.color
                            .frame(width: 28, height: 28)
                            .clipShape(.circle)
                    }
                    Button("Apply", action: applyAccent)
                    Button("Reset to #\(AccentHex.defaultHex)") {
                        AppAccent.shared.reset()
                        accentField = AppAccent.shared.hex
                        accentRejected = false
                    }
                    row("Current", "#" + AppAccent.shared.hex)
                    if accentRejected {
                        Text("Not a 6-digit hex colour; ignored.").foregroundStyle(.secondary)
                    }
                } header: { Text("Accent colour") } footer: {
                    Text("Every accent blue in the app (UserDefaults accentColorHex). The system keyboard's return key is drawn by iOS and keeps its own colour.")
                }

                Section {
                    row("Playlists", "\(playlists.all.count)")
                    row("File at launch", playlists.loadNote)
                    row("Last seeds", recommendations.lastSeeds.isEmpty ? "–" : recommendations.lastSeeds.joined(separator: ", "))
                    row("Last fetch", recommendations.lastFetch?.formatted(date: .omitted, time: .standard) ?? "–")
                    row("Last result", "\(recommendations.lastCount) songs")
                    row("Fallback seed", recommendations.lastFallback ?? "not used")
                    Text(recommendations.lastNote).font(.caption.monospaced())
                    Button("Clear all playlists", role: .destructive) { confirmClear = true }
                        .disabled(playlists.all.isEmpty)
                        .confirmationDialog("Delete all \(playlists.all.count) playlists? This cannot be undone.",
                                            isPresented: $confirmClear, titleVisibility: .visible) {
                            Button("Delete all playlists", role: .destructive) {
                                playlists.clearAll()
                                recommendations.clear()
                                metrics.recordQueueEvent("Debug: all playlists cleared")
                            }
                        }
                } header: { Text("Playlists") } footer: {
                    Text("Recommendations: seeds are video ids; with no plays and no likes the fallback seeds are tried in order (\(FallbackSeeds.all.joined(separator: ", "))). Liked songs are not affected by Clear.")
                }

                Section {
                    Toggle("Old custom dock (fallback)", isOn: $customDock)
                } header: { Text("Dock") } footer: {
                    Text("Off (default since 0.22.0): the native iOS tab bar with the mini player as its accessory. On: the old custom glass dock built from the mockup.")
                }

                Section {
                    Toggle("Show drift diagnostics on Now Playing", isOn: $showDriftDiagnostics)
                } header: { Text("Now Playing") } footer: {
                    Text("A live readout over the Now Playing screen: each condition that gates the background animation, and how many frames were drawn in the last second.")
                }

                Section {
                    Button("Mark links as expired") { player.debugMarkLinksExpired() }
                } header: { Text("Stream links") } footer: {
                    Text("The current and prepared songs get new links on the next resume, as if theirs had expired. Pause first, then press this, then resume.")
                }

                Section {
                    row("Process start to first screen", metrics.launchMs.map(Self.ms) ?? "–")
                    if metrics.launchWasPrewarmed {
                        Text("iOS prewarmed this launch, so the number is too high.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } header: { Text("Launch") } footer: {
                    Text("From the kernel's process start time to the first screen appearing. Leaves out the system's work before the process starts.")
                }

                Section {
                    if metrics.tapToSound.isEmpty {
                        Text("No plays yet").foregroundStyle(.secondary)
                    }
                    ForEach(metrics.tapToSound) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(Self.ms(entry.totalMs))  \(entry.videoID)")
                                .font(.body.monospacedDigit().bold())
                            ForEach(Self.detailLines(entry), id: \.self) { line in
                                Text(line).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: { Text("Tap to sound (newest first)") } footer: {
                    Text("Fetch: YouTubeKit's stream fetch (pages, player responses, signature solving). Wait: waitUntilAvailable (preroll ad period). Buffer: URL ready until AVPlayer plays. Memory is now / peak since launch; a peak that rises between two points happened in between.")
                }

                Section {
                    if let result = metrics.probeResult {
                        Text(result).font(.caption.monospaced())
                    }
                    Button(probing ? "Probing…" : "Probe current stream") { probe() }
                        .disabled(probing || player.stream == nil || player.state == .playing || player.state == .buffering)
                } header: { Text("Stream probe") } footer: {
                    Text("Pause first. Downloads the first 512 KB of the current stream twice, with and without a Range header (about 1 MB), to measure time to first byte and speed and to see whether YouTube throttles open-ended requests.")
                }

                Section {
                    if let search = metrics.lastSearch {
                        row("Query", search.query)
                        row("Network", Self.ms(search.timing.networkMs))
                        row("Parse", Self.ms(search.timing.parseMs))
                        row("Response", "\(search.timing.bytes / 1024) KB, \(search.count) songs")
                    } else {
                        Text("No searches yet").foregroundStyle(.secondary)
                    }
                    if let detail = metrics.lastSearchDetail {
                        Text(detail).font(.caption.monospaced()).textSelection(.enabled)
                    }
                } header: { Text("Last search") } footer: {
                    Text("Only searches that went to the network; repeated queries come from the in-memory cache.")
                }

                Section {
                    Text(player.queueDebugLine).font(.caption.monospaced())
                    Text(player.autoplayDebugLine).font(.caption.monospaced())
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(player.sleepDebugLine(at: context.date)).font(.caption.monospaced())
                    }
                    if metrics.radioLog.isEmpty {
                        Text("No radio requests yet").foregroundStyle(.secondary)
                    }
                    ForEach(metrics.radioLog.prefix(3), id: \.self) {
                        Text($0).font(.caption.monospaced()).textSelection(.enabled)
                    }
                } header: { Text("Queue and autoplay") } footer: {
                    Text("Radio lines: page, HTTP status, size, time, the response's top-level keys and the radio containers found, rows, songs, videos, continuation. Copy all has up to 10.")
                }

                Section {
                    Picker("Style", selection: $glassClear) {
                        Text("clear").tag(true)
                        Text("regular").tag(false)
                    }
                    .pickerStyle(.segmented)
                    Stepper("White fill: \(glassFill)%", value: $glassFill,
                            in: QueueValues.Sheet.fillPercentRange, step: QueueValues.Sheet.fillPercentStep)
                    Stepper("Black dim: \(glassDim)%", value: $glassDim,
                            in: QueueValues.Sheet.dimPercentRange, step: QueueValues.Sheet.dimPercentStep)
                    Stepper("Scrim: \(glassScrim)%", value: $glassScrim,
                            in: QueueValues.Sheet.scrimPercentRange, step: QueueValues.Sheet.scrimPercentStep)
                    Text(queueGlassLine).font(.caption.monospaced()).textSelection(.enabled)
                    Button("Reset to defaults") {
                        glassClear = QueueValues.Sheet.glassClearDefault
                        glassFill = QueueValues.Sheet.fillPercentDefault
                        glassDim = QueueValues.Sheet.dimPercentDefault
                        glassScrim = QueueValues.Sheet.scrimPercentDefault
                    }
                } header: { Text("Queue glass") } footer: {
                    Text("Changes the Queue sheet live (open a song in Now Playing, then the queue). Temporary, for tuning against Spotify.")
                }

                Section {
                    if let since = metrics.previousSessionEndedWhilePlaying {
                        Text("The previous session stopped while playing in the background (went to background \(since.formatted(date: .omitted, time: .standard)), last seen playing \(metrics.previousSessionLastSeen?.formatted(date: .omitted, time: .standard) ?? "unknown")). iOS may have killed it, or it was force-quit or replaced by an install.")
                            .font(.footnote).foregroundStyle(.red)
                    }
                    ForEach(metrics.queueEvents.prefix(8), id: \.self) { Text($0).font(.caption.monospaced()) }
                    ForEach(metrics.solves.prefix(8), id: \.self) { Text($0).font(.caption.monospaced()) }
                    ForEach(metrics.endings.prefix(5), id: \.self) { Text($0).font(.caption.monospaced()) }
                } header: { Text("Queue, solves, endings (newest first)") } footer: {
                    Text("BG/FG: whether the app was in the background when the solve ran. Copy all has the full lists.")
                }

                Section {
                    if metrics.links.isEmpty {
                        Text("No songs finished yet").foregroundStyle(.secondary)
                    }
                    ForEach(metrics.linkSummary, id: \.self) { Text($0).font(.caption.monospaced().bold()) }
                    ForEach(metrics.links.prefix(8), id: \.self) { Text($0).font(.caption.monospaced()) }
                } header: { Text("Links per song (newest first)") } footer: {
                    Text("Recorded when a song ends, fails or is stopped: client, link expiry, how much played, download speed from AVPlayer's own log (no extra requests), last HTTP error and any fallback. Copy all has up to 40.")
                }

                Section {
                    if metrics.clientLog.isEmpty {
                        Text("No extractions yet").foregroundStyle(.secondary)
                    }
                    ForEach(metrics.clientLog.prefix(8), id: \.self) { Text($0).font(.caption.monospaced()) }
                } header: { Text("Clients per extraction (newest first)") } footer: {
                    Text("Which client the chosen stream came from and its preroll ad wait (counted from when that response arrived), then what each client answered: status, response time from its request, preroll ads, itags. Copy all has up to 60.")
                }

                Section {
                    row("Not available", "\(metrics.unavailableCount) of \(metrics.resolveCount) extractions")
                    ForEach(metrics.unavailable.prefix(8), id: \.self) { Text($0).font(.caption.monospaced()) }
                } header: { Text("Not available (newest first)") } footer: {
                    Text("Songs YouTube refused as unavailable, with the search they came from and what each client said.")
                }

                Section {
                    row("Now", memory.map { Self.mb($0.currentMB) } ?? "–")
                    row("Peak since launch", memory.map { Self.mb($0.peakMB) } ?? "–")
                    Button("Refresh") { memory = MemoryProbe.read() }
                } header: { Text("Memory footprint") } footer: {
                    Text("task_info phys_footprint, the number iOS uses to decide when to kill an app. Read only when this screen opens or you tap Refresh.")
                }

                Section {
                    if let test = metrics.battery {
                        row("Start", "\(Self.percent(test.startLevel)) at \(test.startedAt.formatted(date: .omitted, time: .shortened))")
                        if let end = test.endLevel, let ended = test.endedAt {
                            row("Stop", "\(Self.percent(end)) at \(ended.formatted(date: .omitted, time: .shortened))")
                            row("Rate", test.percentPerHour.map { String(format: "%.1f %%/h", $0) } ?? "–")
                            row("Peak memory", test.peakMemoryMB.map(Self.mb) ?? "–")
                            if !test.unpluggedThroughout {
                                Text("Charger was connected at start or stop, so the rate is not valid.")
                                    .font(.footnote).foregroundStyle(.red)
                            }
                        }
                    }
                    if metrics.batteryTestRunning {
                        Button("Stop battery test") { metrics.stopBatteryTest() }
                    } else {
                        Button("Start battery test") { metrics.startBatteryTest() }
                    }
                } header: { Text("Battery") } footer: {
                    Text("Reads the battery level only at start and stop. iOS reports it in 5% steps, so run it for about an hour with the charger unplugged. Compare with Settings › Battery.")
                }

                if let error = metrics.audioSessionError {
                    Section("Audio session") { Text(error).font(.caption) }
                }

                Section {
                    if SheetDragLog.shared.lines.isEmpty {
                        Text("No pulls yet").foregroundStyle(.secondary)
                    }
                    ForEach(Array(SheetDragLog.shared.lines.enumerated()), id: \.offset) {
                        Text($0.element).font(.caption.monospaced())
                    }
                } header: { Text("Sheet drag log (newest first)") } footer: {
                    Text("Pulls on the Queue sheet and the sleep timer: clock time at began, then ms since began, state, finger translation y and velocity y (pt, pt/s, from where the pull was caught), and on release the decision. The last 60 events; all in Copy all.")
                }

                Section {
                    if metrics.lyricsLog.isEmpty {
                        Text("No lyrics fetched yet").foregroundStyle(.secondary)
                    }
                    ForEach(Array(metrics.lyricsLog.enumerated()), id: \.offset) {
                        Text($0.element).font(.caption.monospaced())
                    }
                } header: { Text("Lyrics (newest first)") } footer: {
                    Text("Per song: the title and artist sent to LRCLIB, what LRCLIB and YouTube Music answered (time, kinds found) and the source used. The last 20; all in Copy all.")
                }

                Section {
                    if metrics.findBarLog.isEmpty {
                        Text("No find bar events yet").foregroundStyle(.secondary)
                    }
                    ForEach(Array(metrics.findBarLog.enumerated()), id: \.offset) {
                        Text($0.element).font(.caption.monospaced())
                    }
                } header: { Text("Find bar (newest first)") } footer: {
                    Text("On focus on/off and keyboard open/close: page y (expected 0.0), the bar's top on screen, scroll offset, keyboard height, pinned. The last 40; all in Copy all.")
                }

                Section {
                    Button("Copy all") { UIPasteboard.general.string = report }
                }
            }
            .navigationTitle("Debug")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func applyAccent() {
        accentRejected = !AppAccent.shared.set(hex: accentField)
        accentField = AppAccent.shared.hex
    }

    private func row(_ label: String, _ value: String) -> some View {
        LabeledContent(label) { Text(value).monospacedDigit() }
    }

    private func probe() {
        guard let url = player.stream?.url else { return }
        probing = true
        Task {
            let result = await StreamProbe.run(url)
            metrics.probeResult = result
            probing = false
        }
    }

    private static func detailLines(_ entry: Metrics.TapToSound) -> [String] {
        var lines: [String] = []
        if entry.attempts > 1 {
            lines.append("\(entry.attempts) attempts (\(entry.attempts - 1) failed); the total counts from the first tap, the lines below are the last attempt")
        }
        if let extract = entry.extract {
            lines += [
                "fetch \(ms(extract.fetchMs)) · wait \(ms(extract.waitMs)) · buffer \(ms(entry.bufferMs))",
                Metrics.chosenLine(extract),
                "mem before fetch \(reading(extract.beforeFetch))",
                "mem after fetch \(reading(extract.afterFetch))",
                "mem after wait \(reading(extract.afterWait))",
            ] + extract.clients.map { "  " + $0 }
        } else {
            lines += ["extract \(ms(entry.resolveMs)) · buffer \(ms(entry.bufferMs))"]
        }
        if let buffer = entry.buffer {
            lines.append("network \(buffer.network)")
            lines.append("stream \(buffer.stream)")
            for event in buffer.events {
                lines.append("  +\(ms(event.ms)) \(event.label)")
            }
            if let loaded = buffer.loadedSecondsAtPlay {
                lines.append(String(format: "buffered at start: %.1f s of audio", loaded))
            }
            lines.append("AVPlayer duration \(buffer.itemDuration) · loaded ranges \(buffer.loadedRanges)")
            lines.append("access log: \(buffer.accessLog ?? "none")")
        }
        return lines
    }

    private var report: String {
        var lines: [String] = []
        let info = Bundle.main.infoDictionary
        lines.append("Build \(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))")
        lines.append("Launch: \(metrics.launchMs.map(Self.ms) ?? "–")\(metrics.launchWasPrewarmed ? " (prewarmed)" : "")")
        for entry in metrics.tapToSound.reversed() {
            lines.append("Tap to sound \(entry.videoID): \(Self.ms(entry.totalMs))")
            lines.append(contentsOf: Self.detailLines(entry).map { "  " + $0 })
        }
        if let since = metrics.previousSessionEndedWhilePlaying {
            lines.append("Previous session stopped while playing in background (went to background \(since.formatted(date: .omitted, time: .standard)), last seen playing \(metrics.previousSessionLastSeen?.formatted(date: .omitted, time: .standard) ?? "unknown"))")
        }
        lines.append(contentsOf: metrics.endings.reversed())
        if !metrics.solves.isEmpty {
            lines.append("Solves:")
            lines.append(contentsOf: metrics.solves.reversed().map { "  " + $0 })
        }
        if !metrics.links.isEmpty {
            lines.append("Links per song:")
            lines.append(contentsOf: metrics.linkSummary.map { "  " + $0 })
            lines.append(contentsOf: metrics.links.reversed().map { "  " + $0 })
        }
        if !metrics.clientLog.isEmpty {
            lines.append("Clients per extraction:")
            lines.append(contentsOf: metrics.clientLog.reversed().map { "  " + $0 })
        }
        lines.append("Not available: \(metrics.unavailableCount) of \(metrics.resolveCount) extractions")
        lines.append(contentsOf: metrics.unavailable.reversed().map { "  " + $0 })
        lines.append(player.queueDebugLine)
        lines.append(player.autoplayDebugLine)
        lines.append(player.sleepDebugLine(at: Date()))
        lines.append(queueGlassLine)
        lines.append("Accent: #\(AppAccent.shared.hex)")
        lines.append("Playlists: \(playlists.all.count) (\(playlists.loadNote)); last seeds \(recommendations.lastSeeds.joined(separator: ", ")); last fetch \(recommendations.lastFetch?.formatted(date: .omitted, time: .standard) ?? "–"), \(recommendations.lastCount) songs; fallback \(recommendations.lastFallback ?? "not used"); \(recommendations.lastNote)")
        lines.append("Lyrics (newest first):")
        lines.append(contentsOf: metrics.lyricsLog.map { "  " + $0 })
        lines.append("Find bar (newest first):")
        lines.append(contentsOf: metrics.findBarLog.map { "  " + $0 })
        lines.append("Sheet drag log (newest first):")
        lines.append(contentsOf: SheetDragLog.shared.lines.map { "  " + $0 })
        if !metrics.radioLog.isEmpty {
            lines.append("Radio responses:")
            lines.append(contentsOf: metrics.radioLog.reversed().map { "  " + $0 })
        }
        if !metrics.queueEvents.isEmpty {
            lines.append("Queue:")
            lines.append(contentsOf: metrics.queueEvents.reversed().map { "  " + $0 })
        }
        if let probe = metrics.probeResult {
            lines.append("Probe:\n" + probe)
        }
        if let search = metrics.lastSearch {
            lines.append("Last search \"\(search.query)\": network \(Self.ms(search.timing.networkMs)), parse \(Self.ms(search.timing.parseMs)), \(search.timing.bytes / 1024) KB, \(search.count) songs")
        }
        if let detail = metrics.lastSearchDetail {
            lines.append("Search response: " + detail)
        }
        if let memory {
            lines.append("Memory: now \(Self.mb(memory.currentMB)), peak \(Self.mb(memory.peakMB))")
        }
        if let test = metrics.battery {
            var line = "Battery: \(Self.percent(test.startLevel)) at \(test.startedAt.formatted(date: .omitted, time: .shortened))"
            if let end = test.endLevel, let ended = test.endedAt {
                line += " -> \(Self.percent(end)) at \(ended.formatted(date: .omitted, time: .shortened))"
                line += test.percentPerHour.map { String(format: ", %.1f %%/h", $0) } ?? ""
                line += test.peakMemoryMB.map { ", peak memory \(Self.mb($0))" } ?? ""
                if !test.unpluggedThroughout { line += " (charger connected: invalid)" }
            } else {
                line += " (running)"
            }
            lines.append(line)
        }
        if let error = metrics.audioSessionError { lines.append("Audio session: \(error)") }
        return lines.joined(separator: "\n")
    }

    private static func reading(_ value: MemoryProbe.Reading?) -> String {
        guard let value else { return "–" }
        return "\(mb(value.currentMB)) / \(mb(value.peakMB))"
    }

    private static func ms(_ value: Double) -> String { "\(Int(value.rounded())) ms" }
    private static func mb(_ value: Double) -> String { String(format: "%.1f MB", value) }
    private static func percent(_ level: Float) -> String { level < 0 ? "unknown" : "\(Int((level * 100).rounded()))%" }
}
