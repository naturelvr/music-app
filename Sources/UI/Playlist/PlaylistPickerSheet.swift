import SwiftUI
import UIKit

/// "Saved in" playlist picker (0.16.0, PickPlaylist board), in a `DragSheet` (y 62, black 50%
/// above; pull down or tap the black to close). No "Find playlist" and no Sort row (Nikola).
///
/// Rows: playlists that already hold the song(s) first, then Liked Songs, then my other
/// playlists (newest created first); the order is fixed while the picker is open.
/// Tapping a playlist adds the song(s) at once (never twice) and shows the check; a checked row
/// stays as it is (removing is the song menu's "Remove from this playlist"). The Liked Songs row
/// likes / unlikes the song; with several songs (the whole Liked list) it is shown checked and
/// does nothing. Changes apply at once; Cancel and Done only close (agreed for 5B).
/// "New playlist" is visible and inert for now (TODO).
struct PlaylistPickerSheet: View {
    let songs: [Song]
    let source: String
    let playlists: Playlists
    let likes: LikedSongs
    let metrics: Metrics
    let onClose: () -> Void

    @State private var order: [PickerLogic.Row]?

    private typealias P = MyPlaylistValues.Picker
    private typealias A = MyPlaylistValues.AddSheet
    private typealias C = MyPlaylistValues.Colours
    private typealias H = HomeValues

    private var ids: [String] { songs.map(\.videoID) }

    private func checked(_ playlist: Playlist) -> Bool {
        PickerLogic.isChecked(songIDs: ids, in: Set(playlist.songs.map(\.videoId)))
    }

    private var likedChecked: Bool {
        PickerLogic.isChecked(songIDs: ids, in: Set(likes.entries.map(\.videoID)))
    }

    var body: some View {
        let all = playlists.all
        let rows = order ?? PickerLogic.order(checked: all.map(checked), likedChecked: likedChecked)
        ZStack(alignment: .topLeading) {
            A.fill

            ScrollView {
                VStack(alignment: .leading, spacing: P.pitch - P.coverSize) {
                    ForEach(rows.indices, id: \.self) { i in
                        switch rows[i] {
                        case .liked:
                            likedRow
                        case let .playlist(index):
                            if all.indices.contains(index) { playlistRow(all[index]) }
                        }
                    }
                }
                .padding(.top, P.rowsTop - P.listTop)
                .padding(.bottom, A.height - P.doneTop + 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .frame(width: H.canvasWidth, height: A.height - P.listTop)
            .offset(y: P.listTop)

            A.fill
                .frame(width: H.canvasWidth, height: P.listTop)
                .allowsHitTesting(false)
            Color.white.opacity(0.35)
                .frame(width: P.grabberWidth, height: P.grabberHeight)
                .clipShape(.rect(cornerRadius: 2))
                .offset(x: P.grabberX, y: A.grabberTop)
                .accessibilityHidden(true)
            textButton(MyPlaylistStrings.pickerCancel) { close("Cancel") }
                .offset(x: P.sideMargin, y: P.topButtonsTop)
            textButton(MyPlaylistStrings.pickerDone) { close("Done (top)") }
                .frame(width: H.canvasWidth - P.rightMargin, alignment: .trailing)
                .offset(y: P.topButtonsTop)
            Text(MyPlaylistStrings.pickerSavedIn)
                .font(.system(size: P.savedInSize, weight: .bold))
                .frame(height: P.savedInLineHeight)
                .offset(x: P.sideMargin, y: P.savedInTop)
                .accessibilityAddTraits(.isHeader)
            Button {
                metrics.recordQueueEvent("Picker: New playlist: not built yet")
            } label: {
                Text(MyPlaylistStrings.pickerNewPlaylist)
                    .font(.system(size: P.topButtonSize, weight: .bold))
                    .foregroundStyle(AppAccent.color)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .frame(width: H.canvasWidth - P.rightMargin, alignment: .trailing)
            .offset(y: P.newPlaylistTop)

            Button { close("Done") } label: {
                Text(MyPlaylistStrings.pickerDone)
                    .font(.system(size: P.doneSize, weight: .bold))
                    .foregroundStyle(P.checkInk)
                    .frame(width: P.doneWidth, height: P.doneHeight)
                    .background(AppAccent.color, in: .rect(cornerRadius: P.doneRadius))
                    .contentShape(.rect(cornerRadius: P.doneRadius))
            }
            .buttonStyle(.plain)
            .offset(x: P.doneX, y: P.doneTop)
        }
        .frame(width: H.canvasWidth, height: A.height, alignment: .topLeading)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: A.radius, topTrailingRadius: A.radius))
        .foregroundStyle(C.text)
        .onAppear {
            // Fixed for as long as the picker is open: a tap does not move rows around.
            order = rows
            metrics.recordQueueEvent("Picker: opened from \(source) for \(songs.count) song(s)")
        }
    }

    // MARK: Rows

    private var likedRow: some View {
        let isChecked = likedChecked
        return row(cover: LibraryCover(item: LibraryItem(id: "liked", title: PlaylistStrings.likedTitle, kind: .liked,
                                                         pinned: true, covers: [], lastChange: .distantPast),
                                       size: P.coverSize, radius: P.coverRadius),
                   name: PlaylistStrings.likedTitle, count: nil, checked: isChecked) {
            guard songs.count == 1, let song = songs.first else { return }
            likes.toggle(song)
            metrics.recordQueueEvent("Picker: \(isChecked ? "unliked" : "liked") \(song.videoID)")
        }
    }

    private func playlistRow(_ playlist: Playlist) -> some View {
        let isChecked = checked(playlist)
        let covers: [URL?]
        switch playlist.collage {
        case .placeholder: covers = []
        case let .single(url): covers = [URL(string: url)]
        case let .grid(urls): covers = urls.map { URL(string: $0) }
        }
        let cover = LibraryCover(item: LibraryItem(id: playlist.id.uuidString, title: playlist.name, kind: .playlist,
                                                   pinned: false, covers: covers, lastChange: playlist.createdAt,
                                                   playlistID: playlist.id),
                                 size: P.coverSize, radius: P.coverRadius)
        return row(cover: cover, name: playlist.name, count: playlist.songs.count, checked: isChecked) {
            guard !isChecked else { return }
            let added = playlists.addAll(songs, to: playlist.id)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            metrics.recordQueueEvent("Picker: added \(added) of \(songs.count) song(s) to \(playlist.name) (from \(source))")
        }
    }

    private func row(cover: LibraryCover, name: String, count: Int?, checked: Bool,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack(alignment: .topLeading) {
                Color.clear
                cover.offset(x: P.coverX)
                Text(name)
                    .font(.system(size: P.nameSize))
                    .lineLimit(1)
                    .frame(width: P.textWidth, height: P.nameLineHeight, alignment: .leading)
                    .offset(x: P.textX, y: count == nil ? P.likedNameTop : P.nameTop)
                if let count {
                    Text(PlaylistStrings.songCount(count))
                        .font(.system(size: P.countSize))
                        .foregroundStyle(P.count)
                        .frame(height: P.countLineHeight)
                        .offset(x: P.textX, y: P.countTop)
                }
                mark(checked)
                    .offset(x: H.canvasWidth - P.rightMargin - P.markSize, y: P.markTop)
            }
            .frame(width: H.canvasWidth, height: P.coverSize, alignment: .topLeading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(checked ? .isSelected : [])
    }

    @ViewBuilder
    private func mark(_ checked: Bool) -> some View {
        if checked {
            ZStack {
                Circle().fill(AppAccent.color)
                PickerCheck()
                    .stroke(P.checkInk, style: StrokeStyle(lineWidth: P.checkStroke, lineCap: .round, lineJoin: .round))
                    .frame(width: P.checkBox, height: P.checkBox)
            }
            .frame(width: P.markSize, height: P.markSize)
        } else {
            MyPlaylistShapes.CircledPlus()
                .stroke(C.ring, style: StrokeStyle(lineWidth: MyPlaylistValues.Row.plusStroke * MyPlaylistValues.Row.plusSize
                                                   / MyPlaylistValues.Row.plusGrid, lineCap: .round))
                .frame(width: MyPlaylistValues.Row.plusSize, height: MyPlaylistValues.Row.plusSize)
        }
    }

    private func textButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: P.topButtonSize, weight: .bold))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func close(_ how: String) {
        metrics.recordQueueEvent("Picker: closed (\(how))")
        onClose()
    }
}

/// Check in a 12 box: (2, 6.5) -> (5, 9.5) -> (10, 3).
private struct PickerCheck: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 12
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + 2 * s, y: rect.minY + 6.5 * s))
        p.addLine(to: CGPoint(x: rect.minX + 5 * s, y: rect.minY + 9.5 * s))
        p.addLine(to: CGPoint(x: rect.minX + 10 * s, y: rect.minY + 3 * s))
        return p
    }
}
