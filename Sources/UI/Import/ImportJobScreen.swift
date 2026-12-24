import SwiftUI

private typealias S = SettingsValues
private typealias C = SettingsValues.Colours
private typealias V = ImportValues

/// One import (0.49.0): finding the songs, then the list to look through, then what was added.
struct ImportJobScreen: View {
    let id: UUID
    let imports: ImportModel
    let sheets: PlaylistSheets
    let onOpen: (AppRoute) -> Void
    let onLibrary: () -> Void
    let onBack: () -> Void

    @State private var confirmCancel = false

    var body: some View {
        let job = imports.job(id)
        SettingsPage(title: job?.isFromFile == true ? job?.service.name ?? "" : ImportStrings.title, onBack: onBack) {
            if let job {
                if !job.isFromFile, let list = job.lists.first { header(job, list) }
                if job.stage == .finding { finding(job) } else { list(job) }
            }
        }
        .alert(ImportStrings.cancelTitle, isPresented: $confirmCancel) {
            Button(ImportStrings.cancelImport, role: .destructive, action: cancel)
            Button(ImportStrings.keep, role: .cancel) {}
        } message: {
            Text(ImportStrings.cancelMessage)
        }
    }

    private func cancel() {
        onBack()
        // Its page is still on the screen while it goes.
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            imports.remove(id)
        }
    }

    /// The playlist's cover, name and service.
    private func header(_ job: ImportJob, _ list: ImportJob.List) -> some View {
        HStack(alignment: .top, spacing: V.Header.gap) {
            ImportCover(covers: job.covers(of: list), size: V.Header.cover, radius: V.Header.radius)
            VStack(alignment: .leading, spacing: V.Header.lineGap) {
                Text(list.name)
                    .font(.system(size: V.Header.nameSize, weight: .bold))
                    .tracking(-0.2)
                Text(ImportStrings.source(job.service, songs: max(job.total ?? 0, list.songs.count + job.goneSongs)))
                    .font(.system(size: V.Header.lineSize))
                    .foregroundStyle(C.rowSecondary)
            }
            .lineLimit(1)
            .padding(.top, V.Header.nameTop)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, V.side)
        .accessibilityElement(children: .combine)
    }

    // MARK: Finding

    @ViewBuilder
    private func finding(_ job: ImportJob) -> some View {
        ImportProgressBar(done: job.done, all: job.songs.count)
            .padding(.top, job.isFromFile ? V.Progress.top : V.Header.progressGap)
        ImportFoot(text: findingFoot(job))
            .padding(.top, V.Progress.footGap)
        if job.isFromFile {
            SettingsSectionTitle(title: ImportStrings.playlists)
            LazyVStack(alignment: .leading, spacing: 0) {
                let turn = job.lists.firstIndex { job.doneCount(in: $0) < $0.songs.count }
                ForEach(job.lists.indices, id: \.self) { index in
                    ImportListRow(job: job, list: job.lists[index], turn: turn.map { index - $0 } ?? -1)
                }
            }
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(job.found, id: \.self) { ImportPlaceRow(job: job, place: $0, end: .tick) }
            }
            .padding(.top, V.Progress.songsGap)
        }
        SettingsGroup {
            ImportRedRow(title: ImportStrings.cancelImport) { if job.isFromFile { confirmCancel = true } else { cancel() } }
        }
        .padding(.top, S.Group.gapAbove)
    }

    private func findingFoot(_ job: ImportJob) -> String {
        switch imports.waiting {
        case .offline: return ImportStrings.offline
        case .refused: return ImportStrings.refused
        case nil:
            guard job.isFromFile, let minutes = imports.minutesLeft(job) else { return ImportStrings.canLeave }
            return ImportStrings.minutesLeft(minutes) + " " + ImportStrings.canLeave
        }
    }

    // MARK: The list

    @ViewBuilder
    private func list(_ job: ImportJob) -> some View {
        let found = job.found, toCheck = job.toCheck, missing = job.missing
        let isAdded = job.stage == .added
        if !job.songs.isEmpty {
            HStack(spacing: S.Stats.gap) {
                SettingsStatTile(value: SettingsStrings.number(found.count), label: isAdded ? ImportStrings.addedTile : ImportStrings.foundTile)
                SettingsStatTile(value: SettingsStrings.number(toCheck.count), label: ImportStrings.toCheckTile)
                SettingsStatTile(value: SettingsStrings.number(missing.count), label: ImportStrings.notFoundTile)
            }
            .padding(.horizontal, S.Stats.side)
            .padding(.top, job.isFromFile ? 0 : V.Header.tilesGap)
        }
        if isAdded || job.songsToAdd > 0 || job.plays > 0 {
            pill(job)
                .padding(.top, job.songs.isEmpty ? 0 : V.List.pillGap)
        }
        if job.isCut, !isAdded {
            cutBox(job)
                .padding(.top, V.List.boxGap)
        } else {
            let foot = isAdded ? ImportStrings.addedFoot(job) : ImportStrings.listFoot(job, toCheck: toCheck.count)
            if !foot.isEmpty {
                ImportFoot(text: foot)
                    .padding(.top, V.Pill.footGap)
            }
        }
        section(ImportStrings.toCheck, job, .toCheck, toCheck, shown: V.List.toCheckShown)
        section(ImportStrings.notFound, job, .missing, missing, shown: V.List.missingShown)
        section(isAdded ? ImportStrings.added : ImportStrings.found, job, .found, found, shown: V.List.foundShown)
        if !isAdded {
            SettingsGroup {
                ImportRedRow(title: ImportStrings.cancelImport) { if job.isFromFile { confirmCancel = true } else { cancel() } }
            }
            .padding(.top, S.Section.gapAbove)
        } else if !toCheck.isEmpty {
            SettingsGroup {
                ImportRedRow(title: ImportStrings.leaveOut, action: cancel)
            }
            .padding(.top, S.Section.gapAbove)
        }
    }

    @ViewBuilder
    private func pill(_ job: ImportJob) -> some View {
        if job.stage != .added {
            ImportPill(title: ImportStrings.add(job)) { imports.add(id) }
        } else if job.isFromFile {
            ImportPill(title: ImportStrings.openLibrary, action: onLibrary)
        } else if let playlist = job.lists.first?.playlistID {
            ImportPill(title: ImportStrings.openPlaylist) { onOpen(.playlist(playlist)) }
        }
    }

    /// The service's own limit, and where the rest is.
    private func cutBox(_ job: ImportJob) -> some View {
        SettingsGroup {
            Text(ImportStrings.cut(job))
                .font(.system(size: V.Guide.textSize))
                .lineSpacing(V.Guide.lineSpacing)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, S.Group.padding)
                .padding(.vertical, S.Stats.padding)
            SettingsDivider()
            ImportLinkRow(title: ImportStrings.getYourFile) { onOpen(.importGuide(job.service)) }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ job: ImportJob, _ part: ImportPart, _ places: [Int], shown: Int) -> some View {
        if !places.isEmpty {
            if places.count > shown {
                SettingsSectionTitle(title: title, more: SettingsStrings.showAll) { onOpen(.importSongs(id, part)) }
            } else {
                SettingsSectionTitle(title: title)
            }
            ForEach(places.prefix(shown), id: \.self) { place in
                ImportPartRow(job: job, place: place, part: part) { sheets.openImportPick(id, place: place) }
            }
        }
    }
}

/// "Show all": every song of one section.
struct ImportSongsScreen: View {
    let id: UUID
    let part: ImportPart
    let imports: ImportModel
    let sheets: PlaylistSheets
    let onBack: () -> Void

    var body: some View {
        let job = imports.job(id)
        SettingsPage(title: title(job), onBack: onBack) {
            if let job {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(places(job), id: \.self) { place in
                        ImportPartRow(job: job, place: place, part: part) { sheets.openImportPick(id, place: place) }
                    }
                }
            }
        }
    }

    private func title(_ job: ImportJob?) -> String {
        switch part {
        case .toCheck: ImportStrings.toCheck
        case .missing: ImportStrings.notFound
        case .found: job?.stage == .added ? ImportStrings.added : ImportStrings.found
        }
    }

    private func places(_ job: ImportJob) -> [Int] {
        switch part {
        case .toCheck: job.toCheck
        case .missing: job.missing
        case .found: job.found
        }
    }
}

/// A song of a section. Those with versions to choose from open "Which one is it?".
private struct ImportPartRow: View {
    let job: ImportJob
    let place: Int
    let part: ImportPart
    let pick: () -> Void

    var body: some View {
        if job.canPick(place) {
            Button(action: pick) { ImportPlaceRow(job: job, place: place, end: end) }
                .buttonStyle(.plain)
        } else {
            ImportPlaceRow(job: job, place: place, end: end)
        }
    }

    private var end: ImportSongRow.End {
        switch part {
        case .toCheck: .chevron
        case .missing: job.canPick(place) ? .chevron : .nothing
        case .found: job.answers[place]?.song?.duration.map { .length($0) } ?? .nothing
        }
    }
}

/// A song by its place in the import.
private struct ImportPlaceRow: View {
    let job: ImportJob
    let place: Int
    let end: ImportSongRow.End

    var body: some View {
        let song = job.songs[place]
        let answer = job.answers[place]
        if let found = answer?.song {
            ImportSongRow(cover: found.artworkURL ?? "", title: found.title, line: found.artist, end: end)
        } else if answer?.isToCheck == true, let first = answer?.choices.first {
            ImportSongRow(cover: first.candidate.artworkURL ?? "", title: song.title,
                          line: first.doubt.map(ImportStrings.reason) ?? "", end: end)
        } else {
            ImportSongRow(cover: nil, title: song.title.isEmpty ? ImportStrings.goneVideo : song.title, line: line(song), end: end)
        }
    }

    /// "The Night Owls • Road trip"
    private func line(_ song: ImportSong) -> String {
        guard job.isFromFile else { return song.artist }
        let list = job.listNames(of: place).first ?? ImportStrings.likedSongs
        return song.artist.isEmpty ? list : song.artist + " • " + list
    }
}

/// A playlist of a file while its songs are being found.
private struct ImportListRow: View {
    let job: ImportJob
    let list: ImportJob.List
    /// 0: its songs are being found; 1: next; below 0: before that one.
    let turn: Int

    var body: some View {
        let done = job.doneCount(in: list)
        let isDone = done == list.songs.count
        let isLater = !isDone && turn != 0
        HStack(spacing: S.Row.gap) {
            ImportCover(covers: isLater ? [] : job.covers(of: list), size: S.Row.cover, radius: S.Row.coverRadius)
            VStack(alignment: .leading, spacing: S.Row.artistGap) {
                Text(list.isLiked ? ImportStrings.likedSongs : list.name)
                    .font(.system(size: S.Row.titleSize))
                    .foregroundStyle(isLater ? V.Colours.laterTitle : C.text)
                Text(isDone ? ImportStrings.foundOf(job.foundCount(in: list), list.songs.count)
                    : turn == 0 ? ImportStrings.findingIn(done, list.songs.count)
                    : turn == 1 ? ImportStrings.next : SettingsStrings.songs(list.songs.count))
                    .font(.system(size: S.Row.artistSize))
                    .monospacedDigit()
                    .foregroundStyle(isLater ? V.Colours.laterLine : C.rowSecondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, S.Row.side)
        .frame(height: S.Row.height)
        .accessibilityElement(children: .combine)
    }
}
