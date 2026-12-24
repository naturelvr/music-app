import SwiftUI

private typealias C = SettingsValues.Colours
private typealias V = ImportValues.Sheet

/// "Which one is it?" (0.49.0): up to three versions of a song that isn't sure. Tapping a cover plays it.
struct ImportPickSheetHost: View {
    let id: UUID
    let place: Int
    let imports: ImportModel
    let player: Player
    let closeRequest: Int
    let onClose: () -> Void
    let onClosed: () -> Void

    @State private var preview: SongPreview

    init(id: UUID, place: Int, imports: ImportModel, player: Player, closeRequest: Int,
         onClose: @escaping () -> Void, onClosed: @escaping () -> Void) {
        self.id = id
        self.place = place
        self.imports = imports
        self.player = player
        self.closeRequest = closeRequest
        self.onClose = onClose
        self.onClosed = onClosed
        _preview = State(initialValue: SongPreview(queue: player))
    }

    var body: some View {
        if let job = imports.job(id), let answer = job.answers[place] {
            let height = V.height(versions: answer.choices.count)
            DragSheet(
                name: "Which one is it",
                frame: CGRect(x: 0, y: HomeValues.canvasHeight - height, width: HomeValues.canvasWidth, height: height),
                scrim: V.scrim,
                closeRequest: closeRequest,
                excluded: { _ in false },
                onClosed: {
                    preview.close()
                    onClosed()
                },
                content: AnyView(ImportPickSheet(song: job.songs[place], service: job.service, choices: answer.choices,
                                                 preview: preview, pick: pick)))
                .onChange(of: player.state) { _, state in
                    if state == .playing { preview.queueStarted() }
                }
                .onDisappear { preview.close() }
        }
    }

    private func pick(_ videoID: String?) {
        preview.close()
        imports.pick(videoID, at: place, of: id)
        onClose()
    }
}

private struct ImportPickSheet: View {
    let song: ImportSong
    let service: ImportService
    let choices: [ImportChoice]
    let preview: SongPreview
    /// Nil: none of these.
    let pick: (String?) -> Void

    var body: some View {
        let height = V.height(versions: choices.count)
        ZStack(alignment: .topLeading) {
            UnevenRoundedRectangle(topLeadingRadius: V.radius, topTrailingRadius: V.radius)
                .fill(ImportValues.Colours.sheet)
            Capsule()
                .fill(ImportValues.Colours.handle)
                .frame(width: 36, height: 5)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
            Text(ImportStrings.which)
                .font(.system(size: 17, weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity)
                .padding(.top, V.titleTop)
            Text(ImportStrings.onService(service, song))
                .font(.system(size: 14))
                .foregroundStyle(ImportValues.Colours.sheetLine)
                .lineLimit(1)
                .padding(.horizontal, ImportValues.side)
                .frame(maxWidth: .infinity)
                .padding(.top, V.lineTop)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(choices, id: \.candidate.videoID) { choice in
                    ImportVersionRow(candidate: choice.candidate, preview: preview) { pick(choice.candidate.videoID) }
                }
            }
            .padding(.top, V.rowsTop)
            let rowsEnd = V.rowsTop + V.row * CGFloat(choices.count)
            Text(ImportStrings.pickHint)
                .font(.system(size: SettingsValues.Foot.size))
                .foregroundStyle(C.foot)
                .padding(.horizontal, ImportValues.side)
                .padding(.top, rowsEnd + V.hintGap)
            Button { pick(nil) } label: {
                Text(ImportStrings.noneOfThese)
                    .font(.system(size: 16, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: V.button)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.horizontal, ImportValues.Pill.side)
            .padding(.top, rowsEnd + V.buttonGap)
        }
        .frame(width: HomeValues.canvasWidth, height: height, alignment: .topLeading)
        .foregroundStyle(C.text)
    }
}

/// One version: its cover plays it, the rest of the row picks it.
private struct ImportVersionRow: View {
    let candidate: ImportCandidate
    let preview: SongPreview
    let pick: () -> Void

    private var isPlaying: Bool { preview.videoID == candidate.videoID }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button(action: pick) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(candidate.title)
                        .font(.system(size: 17))
                    Text([candidate.artist, candidate.duration].compactMap { $0 }.joined(separator: " • "))
                        .font(.system(size: 14))
                        .foregroundStyle(ImportValues.Colours.sheetLine)
                }
                .lineLimit(1)
                .padding(.leading, V.textX)
                .padding(.trailing, V.textRight)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Button { preview.tap(candidate.song) } label: {
                ZStack {
                    CoverArt(url: candidate.artworkURL.flatMap(URL.init(string:)), size: V.cover)
                    sign
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 3)
                }
                .frame(width: V.cover, height: V.cover)
                .clipShape(.rect(cornerRadius: 4))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? ImportStrings.stopListening : ImportStrings.listen)
            .padding(.leading, ImportValues.side)
            .padding(.top, (V.row - V.cover) / 2)
        }
        .frame(height: V.row)
    }

    @ViewBuilder
    private var sign: some View {
        if isPlaying, preview.isLoading {
            ProgressView().tint(.white)
        } else if isPlaying {
            SymbolIcon(name: AppSymbol.pause, width: 14)
        } else {
            PlayGlyph(box: 24)
        }
    }
}
