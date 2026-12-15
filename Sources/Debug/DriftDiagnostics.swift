import SwiftUI

/// Debug only: why the Now Playing background drifts or not. Written by the Now Playing screen and
/// its background; read by a small overlay on Now Playing (toggle on the debug screen, off by default).
/// Not observed, so recording values never triggers extra view updates; the overlay polls twice a second.
@MainActor
final class DriftDiagnostics {
    static let shared = DriftDiagnostics()
    static let overlayKey = "debug.driftOverlay"

    var playerState = "-"
    var iconShowsPause = false
    var visible = false
    var scenePhase = "-"
    var lowPower = false
    var reduceMotion = false
    var running = false
    var timelinePaused = true
    var driftSeconds: Double?
    var circle1 = DriftCurve.identity

    private var frameTimes: [Date] = []

    /// Called once per drawn background frame.
    func frameDrawn(drift: Double?, circle1: DriftCurve.Transform) {
        let now = Date()
        frameTimes.append(now)
        frameTimes.removeAll { now.timeIntervalSince($0) > 1 }
        driftSeconds = drift
        self.circle1 = circle1
    }

    var framesLastSecond: Int {
        let now = Date()
        return frameTimes.filter { now.timeIntervalSince($0) <= 1 }.count
    }
}

/// The live readout shown over Now Playing.
struct DriftDiagnosticsOverlay: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let d = DriftDiagnostics.shared
            let lines = [
                "player.state: \(d.playerState)  (animation needs .playing)",
                "icon shows pause: \(yes(d.iconShowsPause))",
                "screen visible: \(yes(d.visible))",
                "app active: \(d.scenePhase)",
                "Low Power Mode: \(on(d.lowPower))",
                "Reduce Motion: \(on(d.reduceMotion))",
                "=> running: \(yes(d.running)), timeline paused: \(yes(d.timelinePaused))",
                "frames drawn, last 1 s: \(d.framesLastSecond)",
                "drift time: \(d.driftSeconds.map { String(format: "%.1f s", $0) } ?? "none (Reduce Motion)")",
                String(format: "circle 1 offset: x %.1f, y %.1f pt, scale %.3f",
                       Double(d.circle1.dx), Double(d.circle1.dy), Double(d.circle1.scale)),
            ]
            Text(lines.joined(separator: "\n"))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white)
                .padding(8)
                .background(.black.opacity(0.7), in: .rect(cornerRadius: 8))
        }
        .allowsHitTesting(false)
    }

    private func yes(_ value: Bool) -> String { value ? "yes" : "no" }
    private func on(_ value: Bool) -> String { value ? "on" : "off" }
}
