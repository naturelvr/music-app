import PhotosUI
import SwiftUI
import UIKit

/// Name & details (approved demo; Nikola's screenshots). The card's look, 348.6 high, bottom at
/// 867.6; with the keyboard up it sits on the keyboard. Cancel / "Name & details" / Save (accent,
/// greyed until something changes); cover 108 (radius 8) at (15, 84) with a pencil badge: tap = the
/// iOS photo picker; name field 232 x 30 at (138, 84) and description 232 x 61 at (138, 130), both
/// white 12% radius 4; Make public (inert) and Delete playlist rows (the song card's item look).
struct DetailsSheet: View {
    let playlist: Playlist
    let playlists: Playlists
    let metrics: Metrics
    let onClose: () -> Void

    @State private var name: String
    @State private var text: String
    @State private var picked: PhotosPickerItem?
    @State private var newCover: Data?
    @State private var newImage: UIImage?
    @FocusState private var focus: Field?
    private enum Field { case name, description }

    private typealias M = MyPlaylistValues.SongMenu
    static let height: CGFloat = 216
    static let restTop: CGFloat = 651.6
    static let coverSize: CGFloat = 108

    init(playlist: Playlist, playlists: Playlists, metrics: Metrics, onClose: @escaping () -> Void) {
        self.playlist = playlist
        self.playlists = playlists
        self.metrics = metrics
        self.onClose = onClose
        _name = State(initialValue: playlist.name)
        _text = State(initialValue: playlist.description ?? "")
    }

    private var canSave: Bool {
        PlaylistDetailsLogic.canSave(name: name, description: text, coverChanged: newCover != nil,
                                     savedName: playlist.name, savedDescription: playlist.description)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.white.opacity(0.35)
                .frame(width: M.grabberWidth, height: M.grabberHeight)
                .clipShape(.rect(cornerRadius: 2))
                .offset(x: M.grabberX, y: M.grabberTop)
                .accessibilityHidden(true)
            topButton(EditStrings.cancel, colour: MyPlaylistValues.Colours.text) {
                metrics.recordQueueEvent("Name & details: Cancel")
                onClose()
            }
            .offset(x: 15, y: 30)
            Text(MyPlaylistStrings.chipDetails)
                .font(.system(size: 17, weight: .bold))
                .frame(width: 185, height: 22)
                .offset(x: 100, y: 34)
                .accessibilityAddTraits(.isHeader)
            topButton(EditStrings.save, colour: canSave ? AppAccent.color : AppAccent.color.opacity(0.45)) { save() }
                .disabled(!canSave)
                .frame(width: M.width - 15, alignment: .trailing)
                .offset(y: 30)

            // A view of its own (main-actor, so Sendable): the picker takes its label in a Sendable closure.
            let label = CoverPickerLabel(image: newImage ?? playlists.coverImage(playlist.id), playlist: playlist)
            PhotosPicker(selection: $picked, matching: .images, photoLibrary: .shared()) { label }
            .buttonStyle(.plain)
            .accessibilityLabel(EditStrings.changeCover)
            .offset(x: 15, y: 84)

            TextField(EditStrings.playlistName, text: $name)
                .font(.system(size: 17))
                .textFieldStyle(.plain)
                .focused($focus, equals: .name)
                .submitLabel(.done)
                .padding(.horizontal, 8)
                .frame(width: 232, height: 30)
                .background(Color.white.opacity(0.12), in: .rect(cornerRadius: 4))
                .offset(x: 138, y: 84)
                .onChange(of: name) { _, new in
                    if new.count > PlaylistDetailsLogic.maxNameLength { name = String(new.prefix(PlaylistDetailsLogic.maxNameLength)) }
                }
            TextField(EditStrings.addDescription, text: $text, axis: .vertical)
                .font(.system(size: 15))
                .textFieldStyle(.plain)
                .lineLimit(3, reservesSpace: false)
                .focused($focus, equals: .description)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(width: 232, height: 61, alignment: .topLeading)
                .background(Color.white.opacity(0.12), in: .rect(cornerRadius: 4))
                .offset(x: 138, y: 130)
                .onChange(of: text) { _, new in
                    if new.count > PlaylistDetailsLogic.maxDescriptionLength {
                        text = String(new.prefix(PlaylistDetailsLogic.maxDescriptionLength))
                    }
                }
        }
        .frame(width: M.width, height: Self.height, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: M.radius))
        .glassEffect(.regular.tint(M.glassTint), in: .rect(cornerRadius: M.radius))
        .foregroundStyle(MyPlaylistValues.Colours.text)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task { await load(item) }
        }
    }

    private func topButton(_ text: String, colour: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(colour)
                .padding(.horizontal, 9)
                .frame(height: 30)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// The picked photo, cut to a square and made at most 1200 px (a JPEG of about 200 KB).
    private func load(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            metrics.recordQueueEvent("Name & details: the photo could not be read")
            return
        }
        let side = min(image.size.width, image.size.height)
        let target = min(side, 1200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let square = UIGraphicsImageRenderer(size: CGSize(width: target, height: target), format: format).image { _ in
            let scale = target / side
            let w = image.size.width * scale
            let h = image.size.height * scale
            image.draw(in: CGRect(x: (target - w) / 2, y: (target - h) / 2, width: w, height: h))
        }
        newImage = square
        newCover = square.jpegData(compressionQuality: 0.85)
    }

    private func save() {
        guard canSave else { return }
        let c = PlaylistDetailsLogic.cleaned(name: name, description: text)
        playlists.updateDetails(playlist.id, name: c.name, description: c.description, cover: newCover)
        metrics.recordQueueEvent("Name & details: saved \(c.name)\(newCover != nil ? ", new cover" : "")")
        focus = nil
        onClose()
    }
}

/// The cover with a pencil badge: tapping it picks a photo.
private struct CoverPickerLabel: View {
    let image: UIImage?
    let playlist: Playlist

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            cover
                .frame(width: DetailsSheet.coverSize, height: DetailsSheet.coverSize)
                .clipShape(.rect(cornerRadius: 8))
            ZStack {
                Circle().fill(.black.opacity(0.45))
                PencilShape()
                    .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .frame(width: 16, height: 16)
            }
            .frame(width: 30, height: 30)
            .padding(8)
        }
        .contentShape(.rect)
    }

    @ViewBuilder
    private var cover: some View {
        if let image {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            LibraryCover(item: LibraryItem.playlist(playlist), size: DetailsSheet.coverSize, radius: 8)
        }
    }
}

/// Pencil in a 24 grid: M4 20l1-4.5L16 4.5a2.1 2.1 0 0 1 3 3L8 18.5z.
private struct PencilShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var p = Path()
        p.move(to: pt(4, 20))
        p.addLine(to: pt(5, 15.5))
        p.addLine(to: pt(16, 4.5))
        p.addQuadCurve(to: pt(19, 7.5), control: pt(19.6, 3.9))
        p.addLine(to: pt(8, 18.5))
        p.closeSubpath()
        return p
    }
}
