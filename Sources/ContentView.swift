import SwiftUI
import UIKit

/// Phase 1 test screen: play one video ID.
struct ContentView: View {
    let player: Player
    let metrics: Metrics

    /// Rick Astley – Never Gonna Give You Up (official music video).
    @State private var videoID = "dQw4w9WgXcQ"
    @State private var showDebug = false

    private let version: String = {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Music App").font(.largeTitle.bold())

            TextField("Video ID", text: $videoID)
                .textFieldStyle(.roundedBorder)
                .font(.body.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit { player.play(videoID: videoID) }

            HStack(spacing: 12) {
                Button("Play") { player.play(videoID: videoID) }
                    .buttonStyle(.borderedProminent)
                    .disabled(videoID.trimmingCharacters(in: .whitespaces).isEmpty)

                Button(player.state == .paused ? "Resume" : "Pause") { player.togglePause() }
                    .buttonStyle(.bordered)
                    .disabled(![.playing, .buffering, .paused].contains(player.state))

                if player.state == .failed {
                    Button("Retry") { player.retry() }.buttonStyle(.bordered)
                }
            }

            HStack(spacing: 8) {
                if player.state == .resolving || player.state == .buffering {
                    ProgressView()
                }
                Text(stateText).font(.headline)
            }

            if let stream = player.stream {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Codec: \(stream.codec)")
                    Text("Bitrate: \(stream.bitrate.map { "\($0 / 1000) kbps" } ?? "unknown")")
                    Text("URL expires: \(stream.expiresAt.map { $0.formatted(date: .omitted, time: .shortened) } ?? "unknown")")
                }
                .font(.footnote.monospaced())
                .foregroundStyle(.secondary)
            }

            if let error = player.errorText {
                VStack(alignment: .leading, spacing: 8) {
                    ScrollView {
                        Text(error)
                            .font(.footnote.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 220)
                    Button("Copy error") { UIPasteboard.general.string = error }
                        .font(.footnote)
                }
                .padding(12)
                .background(.red.opacity(0.1), in: .rect(cornerRadius: 10))
            }

            Spacer()

            Text("Build \(version)")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
                .onLongPressGesture { showDebug = true }
        }
        .padding()
        .sheet(isPresented: $showDebug) { DebugView(metrics: metrics) }
        .onAppear {
            // Next main-loop turn, so the first frame has been committed.
            Task { @MainActor in
                await Task.yield()
                metrics.recordLaunch()
            }
        }
    }

    private var stateText: String {
        switch player.state {
        case .idle: "Ready"
        case .resolving: "Extracting…"
        case .buffering: "Buffering…"
        case .playing: "Playing"
        case .paused: "Paused"
        case .failed: "Failed"
        }
    }
}
