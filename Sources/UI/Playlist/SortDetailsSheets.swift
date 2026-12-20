import PhotosUI
import SwiftUI
import UIKit

/// Sort sheet (approved demo EditMenusDemo): the song card's look (x 8.5, 385 wide, radius 40,
/// grabber), bottom at 867.6 (top 507 with five options). "Sort by" 15 semibold 60% at (23, 43);
/// options 17.5 / line 22 from 73, pitch 36.4, the chosen one in the accent with a check 22 at 24
/// from the right; "Cancel" 17 semibold 75% centred, 44 high.
struct SortSheet: View {
    let options: [PlaylistSort]
    let current: PlaylistSort
    let onPick: (PlaylistSort) -> Void
    let onCancel: () -> Void

    private typealias M = MyPlaylistValues.SongMenu
    static let firstTop: CGFloat = 73
    static let pitch: CGFloat = 36.4
    static let bottom: CGFloat = 867.6

    /// Cancel's top: 292 with five options (demo); 24.6 under it to the card's bottom.
    static func cancelTop(count: Int) -> CGFloat { 146.4 + CGFloat(count - 1) * pitch }

    static func frame(count: Int) -> CGRect {
        let height = cancelTop(count: count) + 44 + 24.6
        return CGRect(x: M.x, y: bottom - height, width: M.width, height: height)
    }

    var body: some View {
        let size = Self.frame(count: options.count).size
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.ultraThinMaterial)
            M.fill
            Color.white.opacity(0.35)
                .frame(width: M.grabberWidth, height: M.grabberHeight)
                .clipShape(.rect(cornerRadius: 2))
                .offset(x: M.grabberX, y: M.grabberTop)
                .accessibilityHidden(true)
            Text(EditStrings.sortBy)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(MyPlaylistValues.Colours.text.opacity(0.6))
                .offset(x: 23, y: 43)
                .accessibilityAddTraits(.isHeader)
            ForEach(options.indices, id: \.self) { i in
                option(options[i], top: Self.firstTop + CGFloat(i) * Self.pitch)
            }
            Button(action: onCancel) {
                Text(EditStrings.cancel)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(MyPlaylistValues.Colours.text.opacity(0.75))
                    .frame(width: M.width, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .offset(y: Self.cancelTop(count: options.count))
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: M.radius))
        .overlay {
            RoundedRectangle(cornerRadius: M.radius).strokeBorder(M.border, lineWidth: 1).allowsHitTesting(false)
        }
        .foregroundStyle(MyPlaylistValues.Colours.text)
    }

    private func option(_ sort: PlaylistSort, top: CGFloat) -> some View {
        let chosen = sort == current
        return Button { onPick(sort) } label: {
            ZStack(alignment: .topLeading) {
                Color.clear
                Text(EditStrings.sortName(sort))
                    .font(.system(size: 17.5))
                    .foregroundStyle(chosen ? AppAccent.color : MyPlaylistValues.Colours.text)
                    .frame(height: 22)
                    .offset(x: 23, y: 7)
                if chosen {
                    Path { p in
                        p.move(to: CGPoint(x: 4, y: 12.5)); p.addLine(to: CGPoint(x: 9, y: 17.5))
                        p.addLine(to: CGPoint(x: 20, y: 6.5))
                    }
                    .stroke(AppAccent.color, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                    .frame(width: 22, height: 22)
                    .offset(x: M.width - 24 - 22, y: 7)
                }
            }
            .frame(width: M.width, height: Self.pitch, alignment: .topLeading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .offset(y: top - 7)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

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
    let onDelete: () -> Void

    @State private var name: String
    @State private var text: String
    @State private var picked: PhotosPickerItem?
    @State private var newCover: Data?
    @State private var newImage: UIImage?
    @FocusState private var focus: Field?
    private enum Field { case name, description }

    private typealias M = MyPlaylistValues.SongMenu
    static let height: CGFloat = 348.6
    static let restTop: CGFloat = 519
    static let coverSize: CGFloat = 108

    init(playlist: Playlist, playlists: Playlists, metrics: Metrics, onClose: @escaping () -> Void,
         onDelete: @escaping () -> Void) {
        self.playlist = playlist
        self.playlists = playlists
        self.metrics = metrics
        self.onClose = onClose
        self.onDelete = onDelete
        _name = State(initialValue: playlist.name)
        _text = State(initialValue: playlist.description ?? "")
    }

    private var canSave: Bool {
        PlaylistDetailsLogic.canSave(name: name, description: text, coverChanged: newCover != nil,
                                     savedName: playlist.name, savedDescription: playlist.description)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.ultraThinMaterial)
            M.fill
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

            let coverView = cover
            let side = Self.coverSize
            PhotosPicker(selection: $picked, matching: .images, photoLibrary: .shared()) {
                ZStack(alignment: .bottomTrailing) {
                    coverView
                        .frame(width: side, height: side)
                        .clipShape(.rect(cornerRadius: 8))
                    ZStack {
                        Circle().fill(.black.opacity(0.45))
                        MenuIcon.pencil.shape
                            .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                            .frame(width: 16, height: 16)
                    }
                    .frame(width: 30, height: 30)
                    .padding(8)
                }
                .contentShape(.rect)
            }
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

            row(EditStrings.makePublic, icon: .globe, top: 216) {
                metrics.recordQueueEvent("Name & details: Make public: not built yet")
            }
            row(MyPlaylistStrings.menuDelete, icon: .trash, top: 270) {
                focus = nil
                onDelete()
            }
        }
        .frame(width: M.width, height: Self.height, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: M.radius))
        .overlay {
            RoundedRectangle(cornerRadius: M.radius).strokeBorder(M.border, lineWidth: 1).allowsHitTesting(false)
        }
        .foregroundStyle(MyPlaylistValues.Colours.text)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task { await load(item) }
        }
    }

    @ViewBuilder
    private var cover: some View {
        if let image = newImage ?? playlists.coverImage(playlist.id) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            LibraryCover(item: LibraryItem.playlist(playlist), size: Self.coverSize, radius: 8)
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

    private func row(_ title: String, icon: MenuIcon, top: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack(alignment: .topLeading) {
                Color.clear
                MenuGlyphView(glyph: .line(icon), size: M.iconSize, stroke: M.iconStroke)
                    .offset(x: M.iconX, y: (M.pitch - M.iconSize) / 2)
                Text(title)
                    .font(.system(size: M.itemTextSize))
                    .lineLimit(1)
                    .frame(height: M.itemLineHeight)
                    .offset(x: M.itemTextX, y: (M.pitch - M.iconSize) / 2 + M.itemTextBelowIcon)
            }
            .frame(width: M.width, height: M.pitch, alignment: .topLeading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .offset(y: top)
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
