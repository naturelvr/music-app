import SwiftUI
import UIKit

/// The playback error with Copy and Retry (opened by tapping the mini player when playback failed).
struct PlaybackErrorSheet: View {
    let player: Player
    @Binding var isPresented: Bool

    var body: some View {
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
                            isPresented = false
                            player.retry()
                        }
                    } else {
                        Button("Done") { isPresented = false }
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
