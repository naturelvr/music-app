import SwiftUI
import UIKit

/// What is playing, its state, Previous/Pause/Next, and any error with Retry.
/// Tap the bar for the queue (or the error). Long-press the build number for the debug screen.
struct NowPlayingBar: View {
    let player: Player
    let onShowDebug: () -> Void

    @State private var showError = false
    @State private var showQueue = false

    private static let version: String = {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }()

    var body: some View {
        VStack(spacing: 6) {
            if player.state != .idle || player.nowPlaying != nil {
                HStack(spacing: 12) {
                    ArtworkView(url: player.nowPlaying?.artworkURL, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(player.nowPlaying?.title ?? player.lastVideoID ?? "")
                            .font(.subheadline.bold())
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            if player.state == .resolving || player.state == .buffering {
                                ProgressView().controlSize(.mini)
                            }
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(player.state == .failed ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    controls
                }
                .contentShape(.rect)
                .onTapGesture {
                    if player.state == .failed { showError = true } else { showQueue = true }
                }
            }

            Text("Build \(Self.version)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
                .onLongPressGesture(perform: onShowDebug)
        }
        .padding(.horizontal)
        .padding(.top, 10)
        .padding(.bottom, 4)
        .background(.bar)
        .sheet(isPresented: $showError) { errorSheet }
        .sheet(isPresented: $showQueue) { QueueSheet(player: player) }
    }

    private var subtitle: String {
        switch player.state {
        case .idle: withLength(player.nowPlaying?.artist ?? "Ready")
        case .resolving: player.statusNote ?? "Extracting…"
        case .buffering: player.statusNote ?? "Buffering…"
        case .playing: withLength(player.nowPlaying?.artist ?? "Playing")
        case .paused: withLength("Paused")
        case .failed: player.shortError ?? "Failed – tap for details"
        }
    }

    /// Appends the song's real length (YouTube's, not AVPlayer's doubled one).
    private func withLength(_ text: String) -> String {
        guard let seconds = player.currentDuration else { return text }
        return "\(text) · \(formatLength(seconds))"
    }

    @ViewBuilder
    private var controls: some View {
        HStack(spacing: 18) {
            Button { player.previous() } label: {
                Image(systemName: "backward.fill").font(.title3)
            }
            .accessibilityLabel("Previous")
            .disabled(player.currentIndex == nil)

            switch player.state {
            case .failed:
                // Re-checked each minute so Retry returns when a back-off ends.
                TimelineView(.everyMinute) { context in
                    if player.retryEnabled(at: context.date) {
                        Button("Retry") { player.retry() }.buttonStyle(.bordered)
                    }
                }
            case .playing, .buffering:
                Button { player.togglePause() } label: {
                    Image(systemName: "pause.fill").font(.title2)
                }
                .accessibilityLabel("Pause")
            case .paused:
                Button { player.togglePause() } label: {
                    Image(systemName: "play.fill").font(.title2)
                }
                .accessibilityLabel("Resume")
            case .idle, .resolving:
                Image(systemName: "play.fill").font(.title2).hidden()
            }

            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.title3)
            }
            .accessibilityLabel("Next")
            .disabled(!player.hasNext)
        }
        .buttonStyle(.borderless)
    }

    private var errorSheet: some View {
        NavigationStack {
            ScrollView {
                Text(player.errorText ?? "")
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle(player.retryAvailableAt != nil ? "Paused after bot check" : player.canRetry ? "Playback error" : "Can't play this song")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Copy") { UIPasteboard.general.string = player.errorText }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if player.retryEnabled(at: Date()) {
                        Button("Retry") {
                            showError = false
                            player.retry()
                        }
                    } else {
                        Button("Done") { showError = false }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// "3:23" from seconds.
func formatLength(_ seconds: Double) -> String {
    let total = Int(seconds.rounded(.down))
    return String(format: "%d:%02d", total / 60, total % 60)
}

/// The play queue with each song's status.
struct QueueSheet: View {
    let player: Player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(Array(player.queue.enumerated()), id: \.element.id) { index, entry in
                HStack(spacing: 12) {
                    ArtworkView(url: entry.song?.artworkURL, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title)
                            .font(.subheadline)
                            .fontWeight(index == player.currentIndex ? .bold : .regular)
                            .lineLimit(1)
                        Text(Self.status(entry.status))
                            .font(.caption)
                            .foregroundStyle(entry.isSkipped ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                            .lineLimit(1)
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private static func status(_ status: QueueEntry.Status) -> String {
        switch status {
        case .waiting: "Up next"
        case .preparing: "Preparing…"
        case let .retrying(reason): "Will retry (\(reason))"
        case .ready: "Ready"
        case .playing: "Now playing"
        case .played: "Played"
        case let .skipped(reason): "Skipped: \(reason)"
        }
    }
}
