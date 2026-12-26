import SwiftUI

/// The sleep timer in the player's three dots menu (0.36.0; before, a sheet opened from the queue).
/// While it runs: the end time under its name, a tick on the choice, and "Turn off timer".
struct SleepTimerMenu: View {
    let player: Player

    var body: some View {
        Section {
            if player.away != nil { resting } else { menu }
        }
    }

    /// It would stop the music here, but another device plays (0.59.0). A plain row, because iOS never shows a menu
    /// inside a menu in grey.
    private var resting: some View {
        Button {} label: {
            Text(QueueStrings.sleepTitle)
            Image(systemName: AppSymbol.sleepTimer)
        }
        .disabled(true)
    }

    private var menu: some View {
        Menu {
            Section {
                ForEach(QueueValues.SleepTimer.options, id: \.self) { choice in
                    Toggle(QueueStrings.sleepOption(choice), isOn: Binding(
                        get: { player.sleepChoice == choice },
                        set: { _ in player.setSleepTimer(choice) }))
                }
            }
            if player.sleepChoice != nil {
                Section {
                    Button(QueueStrings.sleepTurnOff) { player.turnOffSleepTimer() }
                }
            }
        } label: {
            Text(QueueStrings.sleepTitle)
            if let running { Text(running) }
            Image(systemName: AppSymbol.sleepTimer)
        }
        .tint(.white)
    }

    private var running: String? {
        switch player.sleepChoice {
        case nil: nil
        case .endOfTrack: QueueStrings.sleepEndOfTrack
        case .minutes: player.sleepEndsAt.map { QueueStrings.sleepUntil($0.formatted(date: .omitted, time: .shortened)) }
        }
    }
}
