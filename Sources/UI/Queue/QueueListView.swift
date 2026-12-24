import SwiftUI
import UIKit

/// The queue's song list in the player: a UICollectionView (cells reused, only visible rows exist) with
/// SwiftUI rows (`UIHostingConfiguration`).
///
/// Drag (Nikola, 16 Dec): only the handle starts it. Our own pan gesture on the 44 pt area around
/// the handle drives UICollectionView's interactive movement API (begin / update / end / cancel
/// InteractiveMovement); the collection view moves the other rows out of the way. Everywhere else
/// the normal scroll pan works (it waits only for our pan to fail, which happens as soon as a touch
/// is not on a handle). The dropped position goes to the Player, which changes the real play order.
///
/// Swipe left (0.26.0): iOS's own swipe action, so the layout is a list layout with list cells. A
/// swipe may start on the handle too: our pan leaves sideways movement alone.
struct QueueListView: UIViewRepresentable {
    let ids: [UUID]
    let entries: [UUID: QueueEntry]
    /// The song a mix is bringing in (0.48.0): it stays on top.
    let fixedID: UUID?
    /// Colours and Clear, read by the cells themselves.
    let look: QueueLook
    let onTap: (UUID) -> Void
    /// Swiped away (0.26.0).
    let onRemove: (UUID) -> Void
    /// The row with this ID was dropped at this position of the shown list (0 = next; the fixed row doesn't count).
    let onMove: (UUID, Int) -> Void
    /// Scrolled near the end of the rows shown so far.
    let onNearEnd: () -> Void
    /// Scrolling hides or shows the player's buttons.
    let onControlsHidden: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> QueueListContainer {
        context.coordinator.make(self)
    }

    func updateUIView(_ view: QueueListContainer, context: Context) {
        context.coordinator.update(self)
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDelegate, UIGestureRecognizerDelegate {
        private typealias R = QueueValues.Rows
        private typealias L = QueueValues.List

        private var rep: QueueListView?
        private weak var container: QueueListContainer?
        private weak var collectionView: UICollectionView?
        private var dataSource: UICollectionViewDiffableDataSource<Int, UUID>?
        private var applied = false
        /// A drag is running: updates wait until it ends.
        private var moving = false
        private var pendingApply = false
        private var movingID: UUID?
        private weak var liftedCell: UICollectionViewCell?
        private var grabOffsetY: CGFloat = 0
        private var grabX: CGFloat = 0
        /// Where the last touch went down (to tell handle touches from row taps).
        private var touchDown: CGPoint?
        private var nearEndRequestedAt = -1
        private var controls = QueueControlsHide()
        /// "Queue" and "Clear": the first row, in a section of its own.
        private let headerID = UUID()
        private enum Part { static let header = 0, songs = 1 }
        /// The song each row was last drawn with.
        private var drawn: [UUID: Song] = [:]

        func make(_ rep: QueueListView) -> QueueListContainer {
            self.rep = rep
            var list = UICollectionLayoutListConfiguration(appearance: .plain)
            list.showsSeparators = false
            list.backgroundColor = .clear
            list.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
                self?.swipeActions(at: indexPath)
            }
            let view = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: list))
            view.backgroundColor = .clear
            view.showsVerticalScrollIndicator = false
            view.alwaysBounceVertical = true
            view.contentInsetAdjustmentBehavior = .never
            view.contentInset.bottom = Self.bottomInset(controlsHidden: false)
            view.delegate = self
            collectionView = view
            let container = QueueListContainer(collectionView: view)
            self.container = container

            let cells = UICollectionView.CellRegistration<QueueCell, UUID> { [weak self, headerID] cell, _, id in
                cell.height = id == headerID ? QueueValues.Header.height : R.pitch
                self?.configure(cell, id: id)
            }
            let source = UICollectionViewDiffableDataSource<Int, UUID>(collectionView: view) { view, indexPath, id in
                view.dequeueConfiguredReusableCell(using: cells, for: indexPath, item: id)
            }
            source.reorderingHandlers.canReorderItem = { [headerID] id in id != headerID }
            source.reorderingHandlers.didReorder = { [weak self] transaction in
                self?.didReorder(transaction)
            }
            dataSource = source

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            view.addGestureRecognizer(pan)
            view.panGestureRecognizer.require(toFail: pan)

            apply(animated: false)
            return container
        }

        func update(_ rep: QueueListView) {
            self.rep = rep
            if moving {
                pendingApply = true
                return
            }
            apply(animated: applied)
        }

        private func apply(animated: Bool) {
            guard let rep, let dataSource, let collectionView else { return }
            let ids = rep.ids
            let changed = ids.filter { drawn[$0] != nil && drawn[$0] != rep.entries[$0]?.song }
            guard !applied || !changed.isEmpty || [headerID] + ids != dataSource.snapshot().itemIdentifiers else { return }
            var snapshot = NSDiffableDataSourceSnapshot<Int, UUID>()
            snapshot.appendSections([Part.header, Part.songs])
            snapshot.appendItems([headerID], toSection: Part.header)
            snapshot.appendItems(ids, toSection: Part.songs)
            // Only rows whose song changed: an open swipe is left alone.
            snapshot.reconfigureItems(changed)
            dataSource.apply(snapshot, animatingDifferences: animated) { [weak self, weak collectionView] in
                // The list may have become too short to keep the buttons hidden.
                if let self, let collectionView { self.updateControls(collectionView) }
            }
            applied = true
        }

        // MARK: The player's buttons

        private static func bottomInset(controlsHidden: Bool) -> CGFloat {
            (controlsHidden ? 0 : L.height - L.shownHeight) + L.endGap
        }

        private func updateControls(_ view: UIScrollView) {
            let furthest = view.contentSize.height + Self.bottomInset(controlsHidden: true) - view.bounds.height
            guard controls.scrolled(to: Double(view.contentOffset.y), maxHidden: Double(furthest),
                                    byFinger: view.isDragging || view.isDecelerating) else { return }
            let hidden = controls.hidden
            view.contentInset.bottom = Self.bottomInset(controlsHidden: hidden)
            container?.setControlsHidden(hidden)
            // Not in the middle of a SwiftUI update.
            Task { @MainActor [weak self] in self?.rep?.onControlsHidden(hidden) }
        }

        // MARK: Cells

        private func configure(_ cell: UICollectionViewCell, id: UUID) {
            cell.backgroundConfiguration = .clear()
            cell.layer.zPosition = 0
            cell.layer.shadowOpacity = 0
            if id == headerID, let look = rep?.look {
                cell.contentConfiguration = UIHostingConfiguration { QueueHeader(look: look).fromCellTop() }
                    .margins(.all, 0)
                    .minSize(width: 0, height: 0)
                return
            }
            guard let rep, let entry = rep.entries[id] else {
                cell.contentConfiguration = nil
                return
            }
            drawn[id] = entry.song
            cell.contentConfiguration = UIHostingConfiguration {
                QueueRow(entry: entry, look: rep.look).fromCellTop()
            }
            .margins(.all, 0)
            .minSize(width: 0, height: 0)
            .background { Color.clear }
        }

        // MARK: Swipe to remove

        private func swipeActions(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
            guard !moving, let id = dataSource?.itemIdentifier(for: indexPath), id != headerID, id != rep?.fixedID else { return nil }
            let remove = UIContextualAction(style: .destructive, title: nil) { [weak self] _, _, done in
                guard let self, let dataSource = self.dataSource else { return done(false) }
                var snapshot = dataSource.snapshot()
                snapshot.deleteItems([id])
                dataSource.apply(snapshot, animatingDifferences: true)
                self.drawn[id] = nil
                self.rep?.onRemove(id)
                done(true)
            }
            remove.image = UIImage(systemName: "trash")
            remove.accessibilityLabel = QueueStrings.remove
            return UISwipeActionsConfiguration(actions: [remove])
        }

        // MARK: Taps

        func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            collectionView.deselectItem(at: indexPath, animated: false)
            // A tap on the handle is not a row tap.
            if let touchDown, touchDown.x >= R.handleTouchMinX && touchDown.x <= R.handleTouchMaxX { return }
            guard let id = dataSource?.itemIdentifier(for: indexPath), id != headerID else { return }
            rep?.onTap(id)
        }

        // MARK: Load more

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let rep, !moving else { return }
            let count = rep.ids.count
            let remaining = scrollView.contentSize.height - (scrollView.contentOffset.y + scrollView.bounds.height)
            if remaining < CGFloat(L.loadMoreWithin) * R.pitch && nearEndRequestedAt != count {
                nearEndRequestedAt = count
                rep.onNearEnd()
            }
            updateControls(scrollView)
        }

        // MARK: Drag by the handle

        /// iOS's swipe down that closes the player waits: a drag on a handle moves the row.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard let view = collectionView, other is UIPanGestureRecognizer, let owner = other.view else { return false }
            return !owner.isDescendant(of: view)
        }

        /// Songs never go above "Queue".
        func collectionView(_ collectionView: UICollectionView,
                            targetIndexPathForMoveOfItemFromOriginalIndexPath originalIndexPath: IndexPath,
                            atCurrentIndexPath currentIndexPath: IndexPath,
                            toProposedIndexPath proposedIndexPath: IndexPath) -> IndexPath {
            let first = rep?.fixedID.flatMap { dataSource?.indexPath(for: $0) } == nil ? 0 : 1
            return proposedIndexPath.section == Part.header || proposedIndexPath.item < first
                ? IndexPath(item: first, section: Part.songs) : proposedIndexPath
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if let view = collectionView { touchDown = touch.location(in: view) }
            return true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let view = collectionView, let start = touchDown, !moving else { return false }
            guard start.x >= R.handleTouchMinX && start.x <= R.handleTouchMaxX else { return false }
            // Sideways on the handle: iOS's swipe to remove.
            if let pan = gestureRecognizer as? UIPanGestureRecognizer {
                let v = pan.velocity(in: view)
                if abs(v.x) > abs(v.y) { return false }
            }
            guard let place = view.indexPathForItem(at: start), place.section == Part.songs else { return false }
            return dataSource?.itemIdentifier(for: place) != rep?.fixedID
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
            cell.layer.shadowOffset = CGSize(width: 0, height: 6)
            cell.layer.shadowRadius = R.liftShadowRadius
            // Lit across the full width (0.36.0), not enlarged.
            var lit = UIBackgroundConfiguration.clear()
            lit.backgroundColor = UIColor(white: 1, alpha: R.liftFill)
            cell.backgroundConfiguration = lit
            UIView.animate(withDuration: 0.15) { cell.layer.shadowOpacity = R.liftShadowOpacity }
        }

        private func finishMove() {
            moving = false
            movingID = nil
            if let cell = liftedCell {
                UIView.animate(withDuration: 0.2, animations: {
                    cell.backgroundConfiguration = .clear()
                    cell.layer.shadowOpacity = 0
                }, completion: { _ in cell.layer.zPosition = 0 })
            }
            liftedCell = nil
            if pendingApply {
                pendingApply = false
                apply(animated: true)
            }
        }

        /// The collection view dropped the row; its new place in the shown list goes to the Player.
        private func didReorder(_ transaction: NSDiffableDataSourceTransaction<Int, UUID>) {
            guard let id = movingID ?? transaction.difference.insertions.first.map({
                switch $0 {
                case let .insert(_, element, _): element
                case let .remove(_, element, _): element
                }
            }) else { return }
            // A mix may have begun or ended under the finger.
            let order = transaction.finalSnapshot.itemIdentifiers(inSection: Part.songs)
                .filter { $0 == id || $0 != rep?.fixedID && rep?.entries[$0] != nil }
            guard let to = order.firstIndex(of: id) else { return }
            rep?.onMove(id, to)
        }
    }
}

/// A cell that knows its height (0.37.1). Measured by iOS, a row that touches the home bar's area at
/// the screen's bottom grew by the part inside it. With its lower edge right on that line every new
/// height was as good as the last one: iOS measured the row again and again, shrinking it by a pixel
/// each time, and stopped the app after about 85 rounds.
private final class QueueCell: UICollectionViewListCell {
    var height: CGFloat = 0

    override func preferredLayoutAttributesFitting(
        _ layoutAttributes: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutAttributes {
        guard let fixed = layoutAttributes.copy() as? UICollectionViewLayoutAttributes else { return layoutAttributes }
        // Whole pixels, as the layout rounds it: the answer never differs from what it has.
        let scale = max(traitCollection.displayScale, 1)
        fixed.size.height = (height * scale).rounded(.up) / scale
        return fixed
    }
}

private extension View {
    /// Placed from the cell's top, also where the cell is over the home bar's area (0.38.0). iOS adds
    /// that area to a cell's content; a content with a height of its own then was taller than its
    /// cell, was centred in it and slid up to 17 pt over the row above. Clear has no height, so it
    /// only fills what is left, and the row hangs from its top.
    func fromCellTop() -> some View {
        Color.clear.overlay(alignment: .topLeading) { self }
    }
}

/// What the cells show besides their song; they redraw themselves when it changes.
@MainActor
@Observable
final class QueueLook {
    var highlight: Color = .white
    var canClear = false
    @ObservationIgnored var onClear: () -> Void = {}
}

/// "Queue" and "Clear".
private struct QueueHeader: View {
    let look: QueueLook

    private typealias H = QueueValues.Header

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            Text(QueueStrings.title)
                .font(.system(size: H.textSize, weight: .semibold))
                .foregroundStyle(HomeValues.Colours.textMain)
                .frame(height: 2 * H.centreY)
                .offset(x: QueueValues.Rows.coverX)
                .accessibilityAddTraits(.isHeader)
            Button { look.onClear() } label: {
                Text(QueueStrings.clear)
                    .font(.system(size: H.textSize))
                    .foregroundStyle(look.highlight)
                    .opacity(look.canClear ? H.clearOpacity : H.clearOffOpacity)
                    .frame(width: H.clearHitWidth, height: H.clearHitHeight, alignment: .trailing)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!look.canClear)
            .animation(.easeInOut(duration: 0.2), value: look.canClear)
            .offset(x: HomeValues.canvasWidth - QueueValues.Rows.coverX - H.clearHitWidth,
                    y: H.centreY - H.clearHitHeight / 2)
        }
        .frame(width: HomeValues.canvasWidth, height: H.height, alignment: .topLeading)
    }
}

/// One song of the queue, in a 402 x 57.6 cell.
private struct QueueRow: View {
    let entry: QueueEntry
    let look: QueueLook

    private typealias R = QueueValues.Rows

    var body: some View {
        let top = R.coverInCell
        ZStack(alignment: .topLeading) {
            Color.clear
            Group {
                CoverArt(url: entry.song?.artworkURL, size: R.coverSize)
                    .clipShape(.rect(cornerRadius: R.coverRadius))
                    .offset(x: R.coverX, y: top)
                Text(entry.title)
                    .font(.system(size: R.titleSize))
                    .foregroundStyle(HomeValues.Colours.textMain)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: R.textWidth, height: R.titleLineHeight, alignment: .leading)
                    .offset(x: R.textX, y: top + R.titleDY)
                QueueSubtitle(song: entry.song, colour: look.highlight)
                    .frame(width: R.textWidth, height: R.artistLineHeight, alignment: .leading)
                    .clipped()
                    .offset(x: R.textX, y: top + R.artistDY)
            }
            .opacity(OfflineMode.shared.opacity(entry.videoID))
            DragHandleShape()
                .stroke(HomeValues.Colours.textMain.opacity(R.handleOpacity),
                        style: StrokeStyle(lineWidth: R.handleStroke, lineCap: .round))
                .frame(width: R.handleWidth, height: R.handleHeight)
                .offset(x: R.handleX, y: top + R.handleDY)
                .accessibilityLabel(QueueStrings.dragHandle)
        }
        .frame(width: HomeValues.canvasWidth, height: R.pitch, alignment: .topLeading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Holds the list. It always reaches the screen's bottom; a gradient mask ends it above the
/// player's buttons while they show, and lets it grow when they go, so nothing is laid out again
/// while scrolling. Both edges fade out.
final class QueueListContainer: UIView {
    private let host = UIView()
    private let fadeMask = CAGradientLayer()
    private let collectionView: UICollectionView
    private var controlsHidden = false

    private typealias L = QueueValues.List

    init(collectionView: UICollectionView) {
        self.collectionView = collectionView
        super.init(frame: .zero)
        backgroundColor = .clear
        host.backgroundColor = .clear
        addSubview(host)
        host.addSubview(collectionView)
        fadeMask.colors = [UIColor.clear.cgColor, UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        host.layer.mask = fadeMask
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func setControlsHidden(_ hidden: Bool) {
        controlsHidden = hidden
        CATransaction.begin()
        CATransaction.setAnimationDuration(hidden ? L.hideDuration : L.showDuration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: hidden ? .easeIn : .easeOut))
        placeFades()
        CATransaction.commit()
    }

    /// Rows behind the player's buttons take no touches.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) && point.y < (controlsHidden ? bounds.height : L.shownHeight)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        host.frame = bounds
        collectionView.frame = host.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fadeMask.frame = host.bounds
        placeFades()
        CATransaction.commit()
    }

    private func placeFades() {
        guard bounds.height > 0 else { return }
        let end = controlsHidden ? bounds.height : L.shownHeight
        fadeMask.locations = [0, L.fadeTop, end - L.fadeBottom, end].map { NSNumber(value: Double($0 / bounds.height)) }
    }
}
