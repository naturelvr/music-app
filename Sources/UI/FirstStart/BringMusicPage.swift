import SwiftUI

/// "Bring your music": three ways to begin, and an empty library (0.53.0). Each one comes back here when
/// it is done.
struct BringMusicPage: View {
    let services: PageServices
    let backup: Backup
    let onFinish: () -> Void
    /// nil: Google gave the name, so this is the first page.
    var onBack: (() -> Void)?

    @State private var isPicking = false
    @State private var isBusy = false
    /// What the backup added.
    @State private var restored: String?

    private var picked: Int { services.collections.artists.count }

    /// "Finding songs, 412 of 1,739"; nil: nothing was imported.
    private var importLine: String? {
        let imports = services.imports
        if let job = imports.current ?? imports.unfinished.first {
            return ImportStrings.status(job, isCurrent: imports.current?.id == job.id)
        }
        guard restored == nil, !services.playlists.all.isEmpty || !services.likes.isEmpty else { return nil }
        return FirstStartStrings.added
    }

    var body: some View {
        let importLine = self.importLine
        let hasMusic = importLine != nil || picked > 0 || restored != nil
        ZStack(alignment: .topLeading) {
            HomeBackground()
            FirstStartTitle(title: FirstStartStrings.musicTitle, line: FirstStartStrings.musicLine)
                .offset(y: 122)
            VStack(spacing: 12) {
                card(AppSymbol.incoming, 21, FirstStartStrings.importTitle, importLine ?? FirstStartStrings.importLine,
                     height: 92) { services.open(.importMusic) }
                card(AppSymbol.person, 21, FirstStartStrings.artistsTitle,
                     picked > 0 ? FirstStartStrings.picked(picked) : FirstStartStrings.artistsLine,
                     height: 74) { services.open(.pickArtists) }
                card(AppSymbol.backup, 23, FirstStartStrings.backupTitle, restored ?? FirstStartStrings.backupLine,
                     height: 74) { isPicking = true }
                    .modifier(BackupImporter(backup: backup, isPicking: $isPicking, isBusy: $isBusy) {
                        restored = BackupStrings.added($0)
                    })
            }
            .disabled(isBusy)
            .offset(y: 200)
            WideButton(title: hasMusic ? FirstStartStrings.done : FirstStartStrings.empty, isQuiet: !hasMusic, action: onFinish)
                .disabled(isBusy)
                .offset(y: WideButton.top)
            if let onBack { PageBackButton(action: onBack) }
        }
        .firstStartPage()
    }

    private func card(_ symbol: String, _ width: CGFloat, _ title: String, _ line: String, height: CGFloat,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            SettingsGroup {
                HStack(spacing: 14) {
                    SymbolIcon(name: symbol, width: width)
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.12), in: .rect(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: 17, weight: .semibold))
                            .lineLimit(1)
                        Text(line)
                            .font(.system(size: 14))
                            .foregroundStyle(HomeValues.Colours.textMain.opacity(0.62))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    SettingsChevron(colour: SettingsValues.Colours.faint)
                }
                .padding(.horizontal, 16)
                .frame(height: height)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressScaleStyle())
    }
}
