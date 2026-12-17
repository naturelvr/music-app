import SwiftUI
import UIKit

/// "Add to Playlist" (0.16.0, Flow 4; boards AddToPlaylist, AddFind, AddFindResults), shown in a
/// `DragSheet` (full width from y 62, black 55% above it; pull down or tap the black to close).
///
/// Tabs: Songs (this playlist's recommendations, the same rows as on the page), From your Liked
/// Songs, Recently played, Albums (built, no content yet). The field "What would you like to
/// add?" switches to Find: title "Find", a back circle, the chips Songs / Playlists / Albums /
/// Artists / Podcasts (only Songs searches now) and YouTube Music song results.
/// "+" adds the song at once (the page behind updates); a song already in the playlist shows the
/// accent check. Row tap plays the list from that row.
///
/// No jump: the sheet's hosting controller has no keyboard safe area (`DragSheet`), the field is
/// an overlay outside the list's ScrollView, and its top is a pure function of the keyboard
/// height (`AddSheetLayout.fieldTop`): it sits on the keyboard as on the AddFind board. The list
/// never moves.
struct AddToPlaylistSheet: View {
    let playlistID: UUID
    let player: Player
    let playlists: Playlists
    let likes: LikedSongs
    let history: PlayHistory
    let recommendations: PlaylistRecommendations
    let metrics: Metrics

    @State private var tab: AddSheetTab = .songs
    @State private var findMode = false
    @State private var search: SearchModel
    @FocusState private var fieldFocused: Bool
    @State private var keyboardHeight: CGFloat = 0

    private typealias A = MyPlaylistValues.AddSheet
    private typealias R = MyPlaylistValues.Row
    private typealias C = MyPlaylistValues.Colours
    private typealias H = HomeValues

    init(playlistID: UUID, player: Player, playlists: Playlists, likes: LikedSongs, history: PlayHistory,
         recommendations: PlaylistRecommendations, metrics: Metrics) {
        self.playlistID = playlistID
        self.player = player
        self.playlists = playlists
        self.likes = likes
        self.history = history
        self.recommendations = recommendations
        self.metrics = metrics
        // Its own search model, so the Search tab's query and results are not touched.
        _search = State(initialValue: SearchModel(backend: YTMusicSearch(), metrics: metrics))
    }

    private var playlist: Playlist? { playlists.playlist(playlistID) }

    /// The rows of the current tab (or the Find results).
    private var songs: [Song] {
        if findMode { return search.results }
        switch tab {
        case .songs: return recommendations.state(playlistID).list?.shown ?? []
        case .liked: return likes.songs
        case .recent: return history.entries.map(\.song)
        case .albums: return []
        }
    }

    private var fieldTop: CGFloat {
        CGFloat(AddSheetLayout.fieldTop(findMode: findMode, keyboardHeight: Double(keyboardHeight),
                                        screenHeight: Double(H.canvasHeight), sheetTop: Double(A.top)))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            A.fill

            list
                .frame(width: H.canvasWidth, height: A.height - A.listTop)
                .offset(y: A.listTop)

            if findMode {
                // AddFindResults: solid under the field once the keyboard is closed.
                A.fill
                    .frame(width: H.canvasWidth, height: max(0, A.height - fieldTop - A.fieldHeight))
                    .offset(y: fieldTop + A.fieldHeight)
                    .allowsHitTesting(false)
            } else {
                LinearGradient(stops: [.init(color: A.fill.opacity(0), location: 0),
                                       .init(color: A.fill, location: A.fadeSolidFrom),
                                       .init(color: A.fill, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(width: H.canvasWidth, height: A.fadeHeight)
                    .offset(y: A.fadeTop)
                    .allowsHitTesting(false)
            }

            // Header: grabber, title, back (Find), chips. Above the list, never scrolling.
            A.fill
                .frame(width: H.canvasWidth, height: A.listTop)
                .allowsHitTesting(false)
            A.grabber
                .frame(width: A.grabberWidth, height: A.grabberHeight)
                .clipShape(.rect(cornerRadius: A.grabberRadius))
                .offset(x: A.grabberX, y: A.grabberTop)
                .accessibilityHidden(true)
            Text(findMode ? MyPlaylistStrings.addSheetFind : MyPlaylistStrings.addSheetTitle)
                .font(.system(size: A.titleSize, weight: .bold))
                .lineLimit(1)
                .frame(width: H.canvasWidth, height: A.titleLineHeight)
                .offset(y: A.titleTop)
                .accessibilityAddTraits(.isHeader)
            if findMode { backButton }
            chips
                .offset(y: A.chipsTop)

            field
                .offset(x: A.fieldX, y: fieldTop)
        }
        .frame(width: H.canvasWidth, height: A.height, alignment: .topLeading)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: A.radius, topTrailingRadius: A.radius))
        .foregroundStyle(C.text)
        .ignoresSafeArea()
        .ignoresSafeArea(.keyboard)
        .onAppear {
            recommendations.ensureLoaded(playlistID)
            metrics.recordQueueEvent("Add sheet: opened for \(playlist?.name ?? "?")")
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let height = max(0, H.canvasHeight - frame.minY)
            withAnimation(Self.keyboardAnimation(note)) { keyboardHeight = height }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { note in
            withAnimation(Self.keyboardAnimation(note)) { keyboardHeight = 0 }
        }
        .onChange(of: fieldFocused) { _, focused in
            metrics.recordFindBar(String(format: "Add sheet: focus %@ | field y %.1f | keyboard h %.1f",
                                         focused ? "on" : "off", fieldTop, keyboardHeight))
        }
    }

    /// The field rides with the keyboard at the keyboard's own duration.
    private static func keyboardAnimation(_ note: Notification) -> Animation {
        let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
        return .easeOut(duration: duration)
    }

    // MARK: List

    private var list: some View {
        let inPlaylist = Set(playlist?.songs.map(\.videoId) ?? [])
        let rows = songs
        let current = player.nowPlaying?.videoID
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: R.pitch - R.height) {
                ForEach(rows) { song in
                    AddableSongRow(song: song, isCurrent: song.videoID == current,
                                   added: inPlaylist.contains(song.videoID),
                                   onPlay: { play(song, in: rows) },
                                   onAdd: { add(song) })
                        .transition(.asymmetric(insertion: .opacity,
                                                removal: .move(edge: .trailing).combined(with: .opacity)))
                }
            }
            .padding(.top, A.rowsTop - A.listTop)
            .padding(.bottom, max(A.listBottomPadding, keyboardHeight + A.fieldHeight + A.fieldAboveKeyboard))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Chips

    @ViewBuilder
    private var chips: some View {
        if findMode {
            chipRow(FindFilter.allCases.map { filter in
                (title: Self.title(filter), width: A.filterWidths[filter.rawValue], selected: false, action: {
                    if !filter.isAvailable {
                        metrics.recordQueueEvent("Add sheet: Find \(Self.title(filter)): not built yet")
                    }
                })
            })
        } else {
            chipRow(AddSheetTab.allCases.map { t in
                (title: Self.title(t), width: A.tabWidths[t.rawValue], selected: t == tab, action: {
                    tab = t
                    if !t.hasContent { metrics.recordQueueEvent("Add sheet: Albums: not built yet") }
                })
            })
        }
    }

    private func chipRow(_ items: [(title: String, width: CGFloat, selected: Bool, action: () -> Void)]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: A.chipGap) {
                ForEach(items.indices, id: \.self) { i in
                    let item = items[i]
                    Button(action: item.action) {
                        Text(item.title)
                            .font(.system(size: A.chipTextSize, weight: item.selected ? .semibold : .medium))
                            .foregroundStyle(item.selected ? A.chipInkSelected : C.text)
                            .lineLimit(1)
                            .fixedSize()
                            .frame(width: item.width, height: A.chipHeight)
                            .background(item.selected ? AppAccent.color : A.chipFill, in: .rect(cornerRadius: A.chipRadius))
                            .contentShape(.rect(cornerRadius: A.chipRadius))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(item.selected ? .isSelected : [])
                }
            }
            .padding(.horizontal, A.chipSide)
        }
        .scrollIndicators(.hidden)
        .frame(width: H.canvasWidth, height: A.chipHeight)
    }

    private static func title(_ tab: AddSheetTab) -> String {
        switch tab {
        case .songs: MyPlaylistStrings.addSheetSongs
        case .liked: MyPlaylistStrings.addSheetLiked
        case .recent: MyPlaylistStrings.addSheetRecent
        case .albums: MyPlaylistStrings.addSheetAlbums
        }
    }

    private static func title(_ filter: FindFilter) -> String {
        switch filter {
        case .songs: MyPlaylistStrings.addSheetSongs
        case .playlists: MyPlaylistStrings.addSheetPlaylists
        case .albums: MyPlaylistStrings.addSheetAlbums
        case .artists: MyPlaylistStrings.addSheetArtists
        case .podcasts: MyPlaylistStrings.addSheetPodcasts
        }
    }

    // MARK: Field

    @ViewBuilder
    private var field: some View {
        if findMode {
            HStack(spacing: 0) {
                TextField("", text: $search.query)
                    .font(.system(size: A.findTextSize))
                    .foregroundStyle(C.text)
                    .focused($fieldFocused)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .tint(AppAccent.color)
                if !search.query.isEmpty {
                    Button { search.query = "" } label: {
                        ClearCross()
                            .stroke(A.clearInk, style: StrokeStyle(lineWidth: A.clearStroke, lineCap: .round))
                            .frame(width: A.clearSize, height: A.clearSize)
                            .frame(width: 44, height: A.fieldHeight)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(MyPlaylistStrings.addSheetClear)
                    // X box's right edge 17 from the field's right edge.
                    .padding(.trailing, A.clearRight - (44 - A.clearSize) / 2)
                }
            }
            .padding(.leading, A.findPaddingLeft)
            .frame(width: A.fieldWidth, height: A.fieldHeight)
            .background(A.fieldFill, in: .rect(cornerRadius: A.fieldRadius))
        } else {
            Button { enterFind() } label: {
                HStack(spacing: A.restGap) {
                    Magnifier()
                        .stroke(A.restInk, style: StrokeStyle(lineWidth: 2.6 * 16 / 24, lineCap: .round))
                        .frame(width: 16, height: 16)
                    Text(MyPlaylistStrings.addSheetField)
                        .font(.system(size: A.restTextSize))
                        .foregroundStyle(A.restInk)
                        .lineLimit(1)
                }
                .padding(.leading, A.restPaddingLeft)
                .frame(width: A.fieldWidth, height: A.fieldHeight, alignment: .leading)
                .background(A.fieldFill, in: .rect(cornerRadius: A.fieldRadius))
                .contentShape(.rect(cornerRadius: A.fieldRadius))
            }
            .buttonStyle(.plain)
        }
    }

    private var backButton: some View {
        Button { leaveFind() } label: {
            MyPlaylistShapes.Back()
                .stroke(C.text, style: StrokeStyle(lineWidth: MyPlaylistValues.Glass.backStroke * MyPlaylistValues.Glass.backIconSize / 24,
                                                  lineCap: .round, lineJoin: .round))
                .frame(width: MyPlaylistValues.Glass.backIconSize, height: MyPlaylistValues.Glass.backIconSize)
                .frame(width: MyPlaylistValues.Glass.size, height: MyPlaylistValues.Glass.size)
                .glassEffect(.regular, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(MyPlaylistStrings.addSheetBack)
        .offset(x: A.backX, y: A.backTop)
    }

    // MARK: Behaviour

    private func enterFind() {
        findMode = true
        fieldFocused = true
    }

    private func leaveFind() {
        fieldFocused = false
        search.query = ""
        findMode = false
    }

    /// "+": into the playlist at once (top), light haptic; from Songs the row leaves and the
    /// reserve fills one in (as on the page). Already there: nothing changes.
    private func add(_ song: Song) {
        let added = playlists.add(song, to: playlistID)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let from = findMode ? "Find" : Self.title(tab)
        metrics.recordQueueEvent("Playlist: \(added ? "added" : "already had") \(song.videoID) from the Add sheet (\(from))")
        guard added else { return }
        withAnimation(.easeInOut(duration: 0.3)) {
            recommendations.songAdded(song.videoID, to: playlistID)
        }
    }

    private func play(_ song: Song, in rows: [Song]) {
        guard let index = rows.firstIndex(where: { $0.videoID == song.videoID }) else { return }
        fieldFocused = false
        player.playList(rows, startAt: index, context: MyPlaylistStrings.addSheetTitle)
    }
}

/// A row with "+" (Add sheet; Recommended songs use the page's own row): cover with the play
/// triangle, title, artist (E badge), circled "+", or the accent check when already added.
struct AddableSongRow: View {
    let song: Song
    let isCurrent: Bool
    let added: Bool
    let onPlay: () -> Void
    let onAdd: () -> Void

    private typealias R = MyPlaylistValues.Row
    private typealias C = MyPlaylistValues.Colours
    private typealias A = MyPlaylistValues.AddSheet

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button(action: onPlay) {
                ZStack(alignment: .topLeading) {
                    Color.clear
                    ZStack(alignment: .topLeading) {
                        CoverArt(url: song.artworkURL, size: R.coverSize)
                            .clipShape(.rect(cornerRadius: R.coverRadius))
                        MyPlaylistShapes.PlayTriangle()
                            .fill(.white)
                            .frame(width: A.coverPlaySize, height: A.coverPlaySize)
                            .shadow(color: .black.opacity(0.5), radius: A.coverPlayShadow)
                            .offset(x: A.coverPlayInset, y: A.coverPlayInset)
                    }
                    .offset(x: R.coverX)
                    Text(song.title)
                        .font(.system(size: R.titleSize))
                        .foregroundStyle(isCurrent ? AppAccent.color : C.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: R.textWidth, height: R.titleLineHeight, alignment: .leading)
                        .offset(x: R.textX, y: R.titleTop)
                    RowSubtitle(song: song)
                        .frame(width: R.textWidth, height: R.subtitleLineHeight, alignment: .leading)
                        .clipped()
                        .offset(x: R.textX, y: R.subtitleTop)
                }
                .frame(width: HomeValues.canvasWidth, height: R.height, alignment: .topLeading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)

            Button(action: onAdd) {
                Group {
                    if added {
                        AccentCheckCircle(size: R.plusSize, radius: R.plusRingRadius * 24 / R.plusGrid)
                    } else {
                        MyPlaylistShapes.CircledPlus()
                            .stroke(C.ring, style: StrokeStyle(lineWidth: R.plusStroke * R.plusSize / R.plusGrid, lineCap: .round))
                    }
                }
                .frame(width: R.plusSize, height: R.plusSize)
                .frame(width: R.hitSize, height: R.hitSize)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(added)
            .accessibilityLabel(added ? MyPlaylistStrings.addSheetAdded : MyPlaylistStrings.addSong)
            .offset(x: R.plusX - (R.hitSize - R.plusSize) / 2, y: R.plusTop - (R.hitSize - R.plusSize) / 2)
        }
        .frame(width: HomeValues.canvasWidth, height: R.height, alignment: .topLeading)
    }
}

/// X in a 12 box: (1.5, 1.5)-(10.5, 10.5) and (10.5, 1.5)-(1.5, 10.5).
private struct ClearCross: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 12
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + 1.5 * s, y: rect.minY + 1.5 * s))
        p.addLine(to: CGPoint(x: rect.minX + 10.5 * s, y: rect.minY + 10.5 * s))
        p.move(to: CGPoint(x: rect.minX + 10.5 * s, y: rect.minY + 1.5 * s))
        p.addLine(to: CGPoint(x: rect.minX + 1.5 * s, y: rect.minY + 10.5 * s))
        return p
    }
}
