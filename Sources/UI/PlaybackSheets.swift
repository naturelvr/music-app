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
