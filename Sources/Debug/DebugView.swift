import SwiftUI
import UIKit

/// Hidden screen: long-press the build number on the main screen.
struct DebugView: View {
    let metrics: Metrics
    @State private var memory = Metrics.memory()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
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
                            Text(Self.ms(entry.totalMs)).font(.body.monospacedDigit().bold())
                            Text("extract \(Self.ms(entry.resolveMs)) · buffer \(Self.ms(entry.bufferMs))")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                } header: { Text("Tap to sound (newest first)") } footer: {
                    Text("Extract: tap until the stream URL is ready. Buffer: URL ready until AVPlayer reports playing.")
                }

                Section {
                    row("Now", memory.map { Self.mb($0.currentMB) } ?? "–")
                    row("Peak", memory.map { Self.mb($0.peakMB) } ?? "–")
                    Button("Refresh") { memory = Metrics.memory() }
                } header: { Text("Memory footprint") } footer: {
                    Text("task_info phys_footprint, the number iOS uses to decide when to kill an app. Read only when this screen opens or you tap Refresh.")
                }

                if let error = metrics.audioSessionError {
                    Section("Audio session") { Text(error).font(.caption) }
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

    private func row(_ label: String, _ value: String) -> some View {
        LabeledContent(label) { Text(value).monospacedDigit() }
    }

    private var report: String {
        var lines: [String] = []
        let info = Bundle.main.infoDictionary
        lines.append("Build \(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))")
        lines.append("Launch: \(metrics.launchMs.map(Self.ms) ?? "–")\(metrics.launchWasPrewarmed ? " (prewarmed)" : "")")
        for entry in metrics.tapToSound {
            lines.append("Tap to sound: \(Self.ms(entry.totalMs)) (extract \(Self.ms(entry.resolveMs)), buffer \(Self.ms(entry.bufferMs)))")
        }
        if let memory {
            lines.append("Memory: now \(Self.mb(memory.currentMB)), peak \(Self.mb(memory.peakMB))")
        }
        if let error = metrics.audioSessionError { lines.append("Audio session: \(error)") }
        return lines.joined(separator: "\n")
    }

    private static func ms(_ value: Double) -> String { "\(Int(value.rounded())) ms" }
    private static func mb(_ value: Double) -> String { String(format: "%.1f MB", value) }
}
