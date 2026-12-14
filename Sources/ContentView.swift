import SwiftUI

struct ContentView: View {
    private let version: String = {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }()

    var body: some View {
        VStack(spacing: 8) {
            Text("Music App")
                .font(.largeTitle.bold())
            Text("Build \(version)")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}
