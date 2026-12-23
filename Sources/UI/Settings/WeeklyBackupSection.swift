import SwiftUI

/// "Weekly backup" under Backup on the Storage page (0.44.0). Turning it on opens iOS's folder
/// picker; without a folder it goes off again.
struct WeeklyBackupSection: View {
    let backup: Backup

    private typealias S = SettingsValues
    private typealias C = SettingsValues.Colours

    private var weekly: WeeklyBackup { .shared }
    @State private var showPicker = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup {
                SettingsSwitchCell(title: BackupStrings.weekly, hint: BackupStrings.weeklyFoot(weekly), isOn: isOn)
                if weekly.isOn {
                    VStack(spacing: 0) {
                        SettingsDivider()
                        folderRow
                    }
                    .transition(.opacity)
                }
            }
            SettingsFoot(text: BackupStrings.weeklyFoot(weekly))
        }
        .animation(.smooth(duration: S.Playback.openDuration), value: weekly.isOn)
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.folder]) { result in
            if case let .success(folder) = result { weekly.use(folder, for: backup) }
        }
    }

    /// On while the picker is open, so the switch doesn't jump back and forth.
    private var isOn: Binding<Bool> {
        Binding(get: { weekly.isOn || showPicker },
                set: { on in
                    if on { showPicker = true } else { weekly.turnOff() }
                })
    }

    private var folderRow: some View {
        let isGone = weekly.problem == .folder
        return Button { showPicker = true } label: {
            HStack(spacing: S.Group.gap) {
                Text(BackupStrings.folder)
                    .font(.system(size: S.Group.titleSize))
                Spacer(minLength: 0)
                Text(isGone ? BackupStrings.folderGone : weekly.folderName ?? "")
                    .font(.system(size: S.Group.valueSize))
                    .foregroundStyle(isGone ? C.destructive : C.secondary)
                    .lineLimit(1)
                SettingsChevron(colour: C.faint)
            }
            .padding(.horizontal, S.Group.padding)
            .frame(minHeight: S.Group.cellHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
