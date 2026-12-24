import SwiftUI

private typealias S = SettingsValues
private typealias C = SettingsValues.Colours
private typealias V = ImportValues

/// What is in the file, and what of it comes along (0.49.0).
struct ImportFileScreen: View {
    let imports: ImportModel
    let onOpen: (AppRoute) -> Void
    /// The import has started: its page comes instead of this one.
    let onStarted: (UUID) -> Void
    let onBack: () -> Void

    var body: some View {
        SettingsPage(title: imports.file?.contents.service.name ?? ImportStrings.title, onBack: onBack) {
            if let file = imports.file { contents(file) }
        }
    }

    @ViewBuilder
    private func contents(_ file: ImportModel.OpenFile) -> some View {
        let found = file.contents
        SettingsGroupLabel(text: ImportStrings.inFileLabel)
        SettingsGroup {
            if !found.playlists.isEmpty {
                ImportLinkRow(title: ImportStrings.playlists, subtitle: playlistsLine(file),
                              value: chosenLine(file)) {
                    onOpen(.importFilePlaylists)
                }
            }
            if let liked = found.liked {
                if !found.playlists.isEmpty { SettingsDivider() }
                switchRow(found.service == .spotify ? ImportStrings.likedSongs : ImportStrings.librarySongs,
                          found.service == .spotify ? SettingsStrings.songs(liked.songs.count) : ImportStrings.libraryLine(liked.songs.count),
                          isOn: Binding(get: { imports.file?.likedToo ?? true }, set: { imports.file?.likedToo = $0 }))
            }
            if !found.plays.isEmpty {
                if !found.playlists.isEmpty || found.liked != nil { SettingsDivider() }
                switchRow(ImportStrings.listeningHistory, ImportStrings.plays(found.plays.counted, found.plays.span),
                          isOn: Binding(get: { imports.file?.playsToo ?? true }, set: { imports.file?.playsToo = $0 }))
            }
        }
        SettingsFoot(text: ImportStrings.onlyAdds)
        ImportPill(title: ImportStrings.proceed) {
            if let id = imports.startFile() { onStarted(id) }
        }
        .disabled(file.isNothingChosen)
        .opacity(file.isNothingChosen ? 0.4 : 1)
        .padding(.top, S.Group.gapAbove)
        if let unread = ImportStrings.unread(found) { SettingsFoot(text: unread) }
    }

    private func switchRow(_ title: String, _ line: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { SettingsCellText(title: title, subtitle: line) }
            .tint(AppAccent.color)
            .padding(.horizontal, S.Group.padding)
            .frame(minHeight: S.Group.tallCellHeight)
    }

    private func playlistsLine(_ file: ImportModel.OpenFile) -> String {
        ImportStrings.playlists(file.contents.playlists.count, songs: file.contents.playlists.reduce(0) { $0 + $1.songs.count })
    }

    /// "All", "12 of 14", "None"
    private func chosenLine(_ file: ImportModel.OpenFile) -> String {
        let all = file.contents.playlists.count
        if file.chosen.count == all { return ImportStrings.all }
        return file.chosen.isEmpty ? ImportStrings.none : ImportStrings.progress(file.chosen.count, of: all)
    }
}

/// The file's playlists, with a tick at those that come along.
struct ImportFilePlaylistsScreen: View {
    let imports: ImportModel
    let onBack: () -> Void

    var body: some View {
        SettingsPage(title: ImportStrings.playlists, onBack: onBack) {
            if let file = imports.file {
                let all = file.contents.playlists
                SettingsGroup {
                    row(ImportStrings.allPlaylists, nil, mark: file.chosen.count == all.count ? AppSymbol.check : file.chosen.isEmpty ? nil : AppSymbol.minus) {
                        imports.file?.chosen = file.chosen.count == all.count ? [] : Set(all.indices)
                    }
                }
                SettingsGroup {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(all.indices, id: \.self) { index in
                            VStack(alignment: .leading, spacing: 0) {
                                if index > 0 { SettingsDivider() }
                                row(all[index].name, SettingsStrings.songs(all[index].songs.count),
                                    mark: file.chosen.contains(index) ? AppSymbol.check : nil) {
                                    imports.file?.chosen.formSymmetricDifference([index])
                                }
                            }
                        }
                    }
                }
                .padding(.top, S.Group.gapAbove)
            }
        }
    }

    private func row(_ title: String, _ line: String?, mark: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: S.Group.gap) {
                SettingsCellText(title: title, subtitle: line)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let mark {
                    SymbolIcon(name: mark, width: S.Group.checkWidth)
                        .foregroundStyle(AppAccent.color)
                }
            }
            .padding(.horizontal, S.Group.padding)
            .frame(minHeight: line == nil ? S.Group.cellHeight : S.Group.tallCellHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mark == AppSymbol.check ? .isSelected : [])
    }
}
