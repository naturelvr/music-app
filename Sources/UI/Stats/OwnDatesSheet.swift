import SwiftUI

private typealias S = SettingsValues
private typealias C = SettingsValues.Colours
private typealias V = StatsValues.Sheet

/// "Your own dates" (0.51.0), from the calendar button on Your listening.
struct OwnDatesSheetHost: View {
    let stats: Stats
    let closeRequest: Int
    let onClose: () -> Void
    let onClosed: () -> Void

    var body: some View {
        DragSheet(
            name: "Your own dates",
            frame: CGRect(x: 0, y: HomeValues.canvasHeight - V.height, width: HomeValues.canvasWidth, height: V.height),
            scrim: ImportValues.Sheet.scrim,
            closeRequest: closeRequest,
            excluded: { _ in false },
            onClosed: onClosed,
            content: AnyView(OwnDatesSheet(stats: stats, onClose: onClose)))
    }
}

private struct OwnDatesSheet: View {
    let stats: Stats
    let onClose: () -> Void

    @State private var from: Date
    @State private var to: Date
    private let limits: ClosedRange<Date>

    init(stats: Stats, onClose: @escaping () -> Void) {
        self.stats = stats
        self.onClose = onClose
        let today = StatsDates.today
        let first = min(stats.edition?.book.plays.first.map { Int($0.day) } ?? today, today)
        limits = StatsDates.date(first)...StatsDates.date(today)
        // The days shown now, or the last month.
        let days = stats.period.days(today: today) ?? first...today
        _from = State(initialValue: StatsDates.date(min(max(days.lowerBound, first), today)))
        _to = State(initialValue: StatsDates.date(max(min(days.upperBound, today), first)))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            UnevenRoundedRectangle(topLeadingRadius: ImportValues.Sheet.radius, topTrailingRadius: ImportValues.Sheet.radius)
                .fill(ImportValues.Colours.sheet)
            Capsule()
                .fill(ImportValues.Colours.handle)
                .frame(width: 36, height: 5)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
            Text(StatsStrings.ownDates)
                .font(.system(size: 17, weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity)
                .padding(.top, V.titleTop)
            VStack(spacing: 0) {
                row(StatsStrings.from, $from)
                C.divider
                    .frame(height: 1)
                    .padding(.leading, S.Group.padding)
                row(StatsStrings.to, $to)
            }
            .background(C.groupFill, in: .rect(cornerRadius: S.Group.radius))
            .padding(.horizontal, S.Group.side)
            .padding(.top, V.rowsTop)
            ImportPill(title: StatsStrings.show) {
                stats.show(.own(from: min(StatsDates.day(from), StatsDates.day(to)), to: max(StatsDates.day(from), StatsDates.day(to))))
                onClose()
            }
            .padding(.top, V.buttonTop)
        }
        .frame(width: HomeValues.canvasWidth, height: V.height, alignment: .topLeading)
        .foregroundStyle(C.text)
        .tint(AppAccent.color)
        .environment(\.colorScheme, .dark)
    }

    private func row(_ title: String, _ date: Binding<Date>) -> some View {
        DatePicker(title, selection: date, in: limits, displayedComponents: .date)
            .datePickerStyle(.compact)
            .font(.system(size: S.Group.titleSize))
            .padding(.horizontal, S.Group.padding)
            .frame(height: S.Group.cellHeight)
    }
}
