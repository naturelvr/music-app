import SwiftUI
import UIKit

/// Values of the Edit playlist sheet (approved demo EditMenusDemo, from Nikola's Spotify
/// screenshots).
enum EditSheetValues {
    /// Full-screen sheet: top 62, 812 high, radius 40 at the top, #1C1C1E (the picker's), black 50% above.
    static let top: CGFloat = 62
    static let height: CGFloat = 812
    static let radius: CGFloat = 40
    static let fill = Color(hex: 0x1C1C1E)
    static let scrim: Double = 0.5
    /// Cancel / Save: glass pills 44 high at (16, 16) and right 16; 15 semibold, padding 16.
    static let pillTop: CGFloat = 16
    static let pillHeight: CGFloat = 44
    static let pillPadding: CGFloat = 16
    static let pillText: CGFloat = 15
    /// Title 17 bold, centred, line 22 at 27.
    static let titleTop: CGFloat = 27
    static let titleSize: CGFloat = 17
    /// The list from 70 down to the bar area (722).
    static let listTop: CGFloat = 70
    static let barAreaTop: CGFloat = 722
    /// Bottom pills 32 high, radius 16, white 12%; at 752, 16 from the sides, 8 apart.
    static let barTop: CGFloat = 752
    static let barHeight: CGFloat = 32
    static let barSide: CGFloat = 16
    static let barGap: CGFloat = 8
    static let barPadding: CGFloat = 16
    static let barFill = Color.white.opacity(0.12)
    static let offText = Color(hex: 0xF4F6F7, opacity: 0.35)
    /// Rows: pitch 64. Mark (minus / circle) 22 centred at x 31; cover 48 at (50, 8), radius 4, white
    /// play triangle 20 on it; title 17 / 21 at (110, 12), artist 14 / 17 at 60% at (110, 36), to 60
    /// from the right; handle 22 x 14 centred at x 376.
    static let rowHeight: CGFloat = 64
    static let markCentreX: CGFloat = 31
    static let markSize: CGFloat = 22
    static let coverX: CGFloat = 50
    static let coverSize: CGFloat = 48
    static let textX: CGFloat = 110
    static let textRight: CGFloat = 60
    static let titleRowTop: CGFloat = 12
    static let artistRowTop: CGFloat = 36
    static let handleCentreX: CGFloat = 376
    /// Touch areas: the mark (0...56) and the handle (340...402).
    static let markTouchMaxX: CGFloat = 56
    static let handleTouchMinX: CGFloat = 340
    static let selectedFill = Color.white.opacity(0.07)
    static let ring = Color(hex: 0xF4F6F7, opacity: 0.6)
    static let minusRing = Color(hex: 0xF4F6F7, opacity: 0.75)
}

/// Edit playlist: remove (minus), reorder (handle), Select -> Move (To top / To bottom) / Remove.
/// Nothing is saved until Save; Cancel throws the changes away.
struct PlaylistEditSheet: View {
    let playlist: Playlist
    let playlists: Playlists
    let metrics: Metrics
    let onClose: () -> Void

    @State private var session: PlaylistEditSession
    private typealias V = EditSheetValues
    private typealias H = HomeValues

    init(playlist: Playlist, playlists: Playlists, metrics: Metrics, onClose: @escaping () -> Void) {
        self.playlist = playlist
        self.playlists = playlists
        self.metrics = metrics
        self.onClose = onClose
        _session = State(initialValue: PlaylistEditSession(order: playlist.songs.map(\.videoId)))
    }

    private var songsByID: [String: Song] {
        Dictionary(playlist.songs.map { ($0.videoId, $0.song) }, uniquingKeysWith: { a, _ in a })
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            V.fill
            PlaylistEditListView(ids: session.order, songs: songsByID, mode: session.mode, selected: session.selected,
                                 onRemove: { id in withAnimation { session.remove(id) } },
                                 onToggle: { id in session.toggle(id) },
                                 onMove: { id, to in session.move(id, to: to) })
                .frame(width: H.canvasWidth, height: V.barAreaTop - V.listTop)
                .offset(y: V.listTop)
            V.fill
                .frame(width: H.canvasWidth, height: V.height - V.barAreaTop)
                .offset(y: V.barAreaTop)
            header
            bottomBar
                .offset(x: V.barSide, y: V.barTop)
        }
        .frame(width: H.canvasWidth, height: V.height, alignment: .topLeading)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: V.radius, topTrailingRadius: V.radius))
        .foregroundStyle(MyPlaylistValues.Colours.text)
    }

    private var title: String {
        switch session.title {
        case .edit: EditStrings.editPlaylist
        case .selectItems: EditStrings.selectItems
        case let .selected(n): EditStrings.selected(n)
        }
    }

    private var header: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: [.init(color: V.fill, location: 0.7), .init(color: V.fill.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(width: H.canvasWidth, height: 92)
                .allowsHitTesting(false)
            Text(title)
                .font(.system(size: V.titleSize, weight: .bold))
                .lineLimit(1)
                .frame(width: H.canvasWidth - 200, height: 22)
                .offset(x: 100, y: V.titleTop)
                .accessibilityAddTraits(.isHeader)
                .contentTransition(.numericText())
            if session.mode == .edit {
                pill(EditStrings.cancel, enabled: true) {
                    metrics.recordQueueEvent("Edit playlist: Cancel (\(session.changed ? "changes dropped" : "no changes"))")
                    onClose()
                }
                .offset(x: V.barSide, y: V.pillTop)
                pill(EditStrings.save, enabled: session.changed) { save() }
                    .frame(width: H.canvasWidth - V.barSide, alignment: .trailing)
                    .offset(y: V.pillTop)
            }
        }
    }

    private func pill(_ text: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: V.pillText, weight: .semibold))
                .foregroundStyle(enabled ? MyPlaylistValues.Colours.text : V.offText)
                .padding(.horizontal, V.pillPadding)
                .frame(height: V.pillHeight)
                .glassEffect(.regular, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    @ViewBuilder
    private var bottomBar: some View {
        let width = H.canvasWidth - 2 * V.barSide
        HStack(spacing: V.barGap) {
            switch session.mode {
            case .edit:
                barPill(EditStrings.select, enabled: true, fill: true) { session.startSelecting() }
            case .select:
                barCircle(icon: .close) { session.stopSelecting() }
                    .accessibilityLabel(EditStrings.cancel)
                barPill(EditStrings.move, enabled: session.actionsEnabled) { session.showMove() }
                barPill(EditStrings.remove, enabled: session.actionsEnabled) {
                    withAnimation { session.removeSelected() }
                }
            case .move:
                barCircle(icon: .back) { session.backFromMove() }
                    .accessibilityLabel(PlaylistStrings.back)
                barPill(EditStrings.toTop, enabled: true) { withAnimation { session.moveSelected(toTop: true) } }
                barPill(EditStrings.toBottom, enabled: true) { withAnimation { session.moveSelected(toTop: false) } }
            }
        }
        .frame(width: width, height: V.barHeight, alignment: .leading)
    }

    private func barPill(_ text: String, enabled: Bool, fill: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: V.pillText, weight: .semibold))
                .foregroundStyle(enabled ? MyPlaylistValues.Colours.text : V.offText)
                .padding(.horizontal, V.barPadding)
                .frame(maxWidth: fill ? .infinity : nil)
                .frame(height: V.barHeight)
                .background(V.barFill, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private enum BarIcon { case close, back }

    private func barCircle(icon: BarIcon, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Path { p in
                switch icon {
                case .close:
                    p.move(to: CGPoint(x: 1, y: 1)); p.addLine(to: CGPoint(x: 13, y: 13))
                    p.move(to: CGPoint(x: 13, y: 1)); p.addLine(to: CGPoint(x: 1, y: 13))
                case .back:
                    p.move(to: CGPoint(x: 9.5, y: 1)); p.addLine(to: CGPoint(x: 3.5, y: 7)); p.addLine(to: CGPoint(x: 9.5, y: 13))
                }
            }
            .stroke(MyPlaylistValues.Colours.text, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            .frame(width: 14, height: 14)
            .frame(width: V.barHeight, height: V.barHeight)
            .background(V.barFill, in: .circle)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
    }

    private func save() {
        guard session.changed else { return }
        let removed = session.original.count - session.order.count
        playlists.applyEdit(original: session.original, order: session.order, to: playlist.id)
        metrics.recordQueueEvent("Edit playlist: saved \(playlist.name), \(session.order.count) songs, \(removed) removed")
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onClose()
    }
}

/// One row of the Edit sheet.
private struct EditRow: View {
    let song: Song
    let mode: PlaylistEditSession.Mode
    let selected: Bool
    private typealias V = EditSheetValues

    var body: some View {
        ZStack(alignment: .topLeading) {
            (selected ? V.selectedFill : Color.clear)
            mark
                .frame(width: V.markSize, height: V.markSize)
                .offset(x: V.markCentreX - V.markSize / 2, y: (V.rowHeight - V.markSize) / 2)
            ZStack {
                CoverArt(url: song.artworkURL, size: V.coverSize)
                MyPlaylistShapes.PlayTriangle()
                    .fill(.white)
                    .frame(width: 20, height: 20)
                    .shadow(color: .black.opacity(0.35), radius: 3)
            }
            .frame(width: V.coverSize, height: V.coverSize)
            .clipShape(.rect(cornerRadius: 4))
            .offset(x: V.coverX, y: (V.rowHeight - V.coverSize) / 2)
            Text(song.title)
                .font(.system(size: 17))
                .lineLimit(1)
                .frame(width: HomeValues.canvasWidth - V.textX - V.textRight, height: 21, alignment: .leading)
                .offset(x: V.textX, y: V.titleRowTop)
            Text(song.artist)
                .font(.system(size: 14))
                .foregroundStyle(Color(hex: 0xF4F6F7, opacity: 0.6))
                .lineLimit(1)
                .frame(width: HomeValues.canvasWidth - V.textX - V.textRight, height: 17, alignment: .leading)
                .offset(x: V.textX, y: V.artistRowTop)
            Path { p in
                for y in [1.0, 7.0, 13.0] {
                    p.move(to: CGPoint(x: 2, y: y)); p.addLine(to: CGPoint(x: 20, y: y))
                }
            }
            .stroke(V.ring, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            .frame(width: 22, height: 14)
            .offset(x: V.handleCentreX - 11, y: (V.rowHeight - 14) / 2)
            .accessibilityLabel(QueueStrings.dragHandle)
        }
        .frame(width: HomeValues.canvasWidth, height: V.rowHeight, alignment: .topLeading)
        .foregroundStyle(MyPlaylistValues.Colours.text)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var mark: some View {
        switch mode {
        case .edit:
            ZStack {
                Circle().strokeBorder(V.minusRing, lineWidth: 1.6)
                Capsule().fill(V.minusRing).frame(width: 9, height: 1.6)
            }
            .accessibilityLabel(EditStrings.remove)
        case .select, .move:
            if selected {
                AccentCheckCircle(size: V.markSize, radius: 11, stroke: 2.2)
            } else {
                Circle().strokeBorder(V.ring, lineWidth: 1.6)
            }
        }
    }
}

/// The Edit sheet's list: a UICollectionView with SwiftUI rows, reordered by the handle only (the
/// Queue's way, `QueueListView`): our pan on the handle drives the interactive movement; elsewhere
/// the list scrolls. Taps: the minus (Edit mode) removes; in Select / Move mode a row tap toggles it.
struct PlaylistEditListView: UIViewRepresentable {
    let ids: [String]
    let songs: [String: Song]
    let mode: PlaylistEditSession.Mode
    let selected: Set<String>
    let onRemove: (String) -> Void
    let onToggle: (String) -> Void
    /// The row with this id was dropped at this position.
    let onMove: (String, Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UICollectionView { context.coordinator.make(self) }

    func updateUIView(_ view: UICollectionView, context: Context) { context.coordinator.update(self) }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDelegate, UIGestureRecognizerDelegate {
        private typealias V = EditSheetValues
        private var rep: PlaylistEditListView?
        private weak var collectionView: UICollectionView?
        private var dataSource: UICollectionViewDiffableDataSource<Int, String>?
        private var applied = false
        private var moving = false
        private var pendingApply = false
        private var movingID: String?
        private weak var liftedCell: UICollectionViewCell?
        private var grabOffsetY: CGFloat = 0
        private var grabX: CGFloat = 0
        private var touchDown: CGPoint?

        func make(_ rep: PlaylistEditListView) -> UICollectionView {
            self.rep = rep
            let layout = UICollectionViewFlowLayout()
            layout.itemSize = CGSize(width: HomeValues.canvasWidth, height: V.rowHeight)
            layout.minimumLineSpacing = 0
            layout.minimumInteritemSpacing = 0
            let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
            view.backgroundColor = .clear
            view.showsVerticalScrollIndicator = false
            view.alwaysBounceVertical = true
            view.contentInsetAdjustmentBehavior = .never
            view.contentInset.bottom = 24
            view.delegate = self
            collectionView = view

            let cells = UICollectionView.CellRegistration<UICollectionViewCell, String> { [weak self] cell, _, id in
                self?.configure(cell, id: id)
            }
            let source = UICollectionViewDiffableDataSource<Int, String>(collectionView: view) { view, indexPath, id in
                view.dequeueConfiguredReusableCell(using: cells, for: indexPath, item: id)
            }
            source.reorderingHandlers.canReorderItem = { _ in true }
            source.reorderingHandlers.didReorder = { [weak self] transaction in self?.didReorder(transaction) }
            dataSource = source

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            view.addGestureRecognizer(pan)
            view.panGestureRecognizer.require(toFail: pan)
            apply(animated: false)
            return view
        }

        func update(_ rep: PlaylistEditListView) {
            self.rep = rep
            if moving {
                pendingApply = true
                return
            }
            apply(animated: applied)
        }

        private func apply(animated: Bool) {
            guard let rep, let dataSource else { return }
            var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
            snapshot.appendSections([0])
            snapshot.appendItems(rep.ids, toSection: 0)
            snapshot.reconfigureItems(snapshot.itemIdentifiers)
            dataSource.apply(snapshot, animatingDifferences: animated)
            applied = true
        }

        private func configure(_ cell: UICollectionViewCell, id: String) {
            cell.layer.zPosition = 0
            cell.transform = .identity
            cell.layer.shadowOpacity = 0
            cell.backgroundConfiguration = .clear()
            guard let rep, let song = rep.songs[id] else {
                cell.contentConfiguration = nil
                return
            }
            let mode = rep.mode
            let selected = rep.selected.contains(id)
            cell.contentConfiguration = UIHostingConfiguration {
                EditRow(song: song, mode: mode, selected: selected)
            }
            .margins(.all, 0)
            .minSize(width: 0, height: 0)
            .background { Color.clear }
        }

        func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            collectionView.deselectItem(at: indexPath, animated: false)
            guard let rep, let id = dataSource?.itemIdentifier(for: indexPath) else { return }
            let x = touchDown?.x ?? 0
            if x >= V.handleTouchMinX { return }
            switch rep.mode {
            case .edit:
                if x <= V.markTouchMaxX { rep.onRemove(id) }
            case .select, .move:
                rep.onToggle(id)
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if let view = collectionView { touchDown = touch.location(in: view) }
            return true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let view = collectionView, let start = touchDown, !moving, start.x >= V.handleTouchMinX else { return false }
            return view.indexPathForItem(at: start) != nil
        }

        @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
            guard let view = collectionView else { return }
            let point = pan.location(in: view)
            switch pan.state {
            case .began:
                guard let start = touchDown, let indexPath = view.indexPathForItem(at: start),
                      let cell = view.cellForItem(at: indexPath),
                      view.beginInteractiveMovementForItem(at: indexPath) else { return }
                moving = true
                movingID = dataSource?.itemIdentifier(for: indexPath)
                grabOffsetY = start.y - cell.center.y
                grabX = cell.center.x
                lift(cell)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                view.updateInteractiveMovementTargetPosition(CGPoint(x: grabX, y: point.y - grabOffsetY))
            case .changed:
                guard moving else { return }
                view.updateInteractiveMovementTargetPosition(CGPoint(x: grabX, y: point.y - grabOffsetY))
            case .ended:
                guard moving else { return }
                view.endInteractiveMovement()
                finishMove()
            default:
                guard moving else { return }
                view.cancelInteractiveMovement()
                finishMove()
            }
        }

        private func lift(_ cell: UICollectionViewCell) {
            liftedCell = cell
            cell.layer.zPosition = 1
            cell.layer.shadowColor = UIColor.black.cgColor
            cell.layer.shadowOffset = CGSize(width: 0, height: 8)
            cell.layer.shadowRadius = 12
            cell.backgroundColor = UIColor(white: 0.165, alpha: 1)
            UIView.animate(withDuration: 0.15) { cell.layer.shadowOpacity = 0.5 }
        }

        private func finishMove() {
            moving = false
            movingID = nil
            if let cell = liftedCell {
                UIView.animate(withDuration: 0.2, animations: {
                    cell.layer.shadowOpacity = 0
                    cell.backgroundColor = .clear
                }, completion: { _ in cell.layer.zPosition = 0 })
            }
            liftedCell = nil
            if pendingApply {
                pendingApply = false
                apply(animated: true)
            }
        }

        private func didReorder(_ transaction: NSDiffableDataSourceTransaction<Int, String>) {
            guard let id = movingID else { return }
            let order = transaction.finalSnapshot.itemIdentifiers
            guard let to = order.firstIndex(of: id) else { return }
            rep?.onMove(id, to)
        }
    }
}

private extension Color {
    /// sRGB colour from 0xRRGGBB.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}
