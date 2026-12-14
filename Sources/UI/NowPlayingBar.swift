import SwiftUI
import UIKit

/// What is playing, its state, Pause/Resume, and any error with Retry.
/// Long-press the build number to open the debug screen.
struct NowPlayingBar: View {
    let player: Player
    let onShowDebug: () -> Void

    @State private var showError = false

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
                .onTapGesture { if player.state == .failed { showError = true } }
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
    }

    private var subtitle: String {
        switch player.state {
        case .idle: player.nowPlaying?.artist ?? "Ready"
        case .resolving: "Extracting…"
        case .buffering: "Buffering…"
        case .playing: player.nowPlaying?.artist ?? "Playing"
        case .paused: "Paused"
        case .failed: player.shortError ?? "Failed – tap for details"
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch player.state {
        case .failed:
            if player.canRetry {
                Button("Retry") { player.retry() }.buttonStyle(.bordered)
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
            EmptyView()
        }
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
            .navigationTitle(player.canRetry ? "Playback error" : "Can't play this song")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Copy") { UIPasteboard.general.string = player.errorText }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if player.canRetry {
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
