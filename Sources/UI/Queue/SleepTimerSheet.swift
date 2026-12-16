import SwiftUI

/// Sleep timer panel (boards SleepTimer and SleepTimerActive), over a 72% dim, opened from the
/// Queue sheet's Timer button. Board colours kept (#1f1f1f; Nikola, 16 Dec).
/// While a timer runs: "Sleep timer - N min left" (updated every second, rounded up), a blue check
/// on the chosen option and an extra "Turn off timer" row. Choosing an option replaces the timer.
struct SleepTimerSheet: View {
    let player: Player
    let close: () -> Void

    private typealias T = QueueValues.SleepTimer

    var body: some View {
        let active = player.sleepChoice != nil
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ZStack(alignment: .topLeading) {
                T.fill
                Capsule()
                    .fill(QueueValues.Handle.colour)
                    .frame(width: QueueValues.Handle.width, height: QueueValues.Handle.height)
                    .offset(x: QueueValues.Handle.x, y: T.handleY)
                Text(title(at: context.date))
                    .font(.system(size: T.titleSize, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: T.width, height: T.titleLineHeight)
                    .offset(y: T.titleY)
                    .accessibilityAddTraits(.isHeader)
                T.divider
                    .frame(width: T.width, height: 1)
                    .offset(y: T.dividerY)
                ForEach(Array(T.options.enumerated()), id: \.offset) { index, choice in
                    row(QueueStrings.sleepOption(choice), index: index, checked: player.sleepChoice == choice) {
                        player.setSleepTimer(choice)
                        close()
                    }
                }
                if active {
                    row(QueueStrings.sleepTurnOff, index: T.options.count, checked: false) {
                        player.turnOffSleepTimer()
                        close()
                    }
                }
            }
            .frame(width: T.width, height: T.bottom - (active ? T.yActive : T.y), alignment: .topLeading)
            .clipShape(.rect(cornerRadius: T.radius))
            .foregroundStyle(HomeValues.Colours.textMain)
        }
    }

    /// The panel's resting frame in Now Playing (taller while a timer runs: the extra row).
    static func frame(active: Bool) -> CGRect {
        let y = active ? T.yActive : T.y
        return CGRect(x: T.x, y: y, width: T.width, height: T.bottom - y)
    }

    private func title(at now: Date) -> String {
        switch player.sleepChoice {
        case nil: return QueueStrings.sleepTitle
        case .endOfTrack: return QueueStrings.sleepEndOfTrackTitle
        case .minutes:
            let seconds = max(player.sleepEndsAt?.timeIntervalSince(now) ?? 0, 0)
            return QueueStrings.sleepMinutesLeft(Int((seconds / 60).rounded(.up)))
        }
    }

    /// One option: text at x 15.7, the row's touch area one pitch tall around the text.
    private func row(_ text: String, index: Int, checked: Bool, action: @escaping () -> Void) -> some View {
        let top = T.firstOptionY + CGFloat(index) * T.pitch
        let pad = (T.pitch - T.optionLineHeight) / 2
        return Button(action: action) {
            ZStack(alignment: .topLeading) {
                Color.clear
                Text(text)
                    .font(.system(size: T.optionSize))
                    .lineLimit(1)
                    .frame(height: T.optionLineHeight)
                    .offset(x: T.optionX, y: pad)
                if checked {
                    CheckShape.sleepTimer
                        .stroke(QueueValues.accent, style: StrokeStyle(lineWidth: T.checkStroke * T.checkSize / 24,
                                                                      lineCap: .round, lineJoin: .round))
                        .frame(width: T.checkSize, height: T.checkSize)
                        .offset(x: T.checkX, y: pad + T.checkDY)
                }
            }
            .frame(width: T.width, height: T.pitch, alignment: .topLeading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(checked ? .isSelected : [])
        .offset(y: top - pad)
    }
}
