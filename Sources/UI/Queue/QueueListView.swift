import SwiftUI
import UIKit

/// The Queue sheet's song list: a UICollectionView (cells reused, only visible rows exist) with
/// SwiftUI rows (`UIHostingConfiguration`).
///
/// Drag (Nikola, 16 Dec): only the handle starts it. Our own pan gesture on the 44 pt area around
/// the handle drives UICollectionView's interactive movement API (begin / update / end / cancel
/// InteractiveMovement); the collection view moves the other rows out of the way. Everywhere else
/// the normal scroll pan works (it waits only for our pan to fail, which happens as soon as a touch
/// is not on a handle). The dropped position goes to the Player, which changes the real play order.
struct QueueListView: UIViewRepresentable {
    struct Section: Equatable {
        /// 0 = "Next in queue" (added songs), 1 = the rest, 2 = edit mode (everything).
        let id: Int
        let label: String?
        let ids: [UUID]
    }

    let sections: [Section]
    let entries: [UUID: QueueEntry]
    let editing: Bool
    let selected: Set<UUID>
    let onTap: (UUID) -> Void
    /// The row with this ID was dropped at this position of the shown list (0 = next).
    let onMove: (UUID, Int) -> Void
    /// Scrolled near the end of the rows shown so far.
    let onNearEnd: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UICollectionView {
        context.coordinator.make(self)
    }

    func updateUIView(_ view: UICollectionView, context: Context) {
        context.coordinator.update(self)
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDelegateFlowLayout, UIGestureRecognizerDelegate {
        private typealias R = QueueValues.Rows
        private typealias L = QueueValues.List

        private var rep: QueueListView?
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
        private var lastHeaderKey = ""

        func make(_ rep: QueueListView) -> UICollectionView {
            self.rep = rep
            let layout = UICollectionViewFlowLayout()
            layout.itemSize = CGSize(width: QueueValues.Sheet.width, height: R.pitch)
            layout.minimumLineSpacing = 0
            layout.minimumInteritemSpacing = 0
            layout.sectionInset = .zero
            let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
            view.backgroundColor = .clear
            view.showsVerticalScrollIndicator = false
            view.alwaysBounceVertical = true
            view.contentInsetAdjustmentBehavior = .never
            view.contentInset.bottom = L.bottomInset
            view.delegate = self
            collectionView = view

            let cells = UICollectionView.CellRegistration<UICollectionViewCell, UUID> { [weak self] cell, _, id in
                self?.configure(cell, id: id)
            }
            let headers = UICollectionView.SupplementaryRegistration<UICollectionViewCell>(
                elementKind: UICollectionView.elementKindSectionHeader
            ) { [weak self] header, _, indexPath in
                self?.configureHeader(header, section: indexPath.section)
            }
            let source = UICollectionViewDiffableDataSource<Int, UUID>(collectionView: view) { view, indexPath, id in
                view.dequeueConfiguredReusableCell(using: cells, for: indexPath, item: id)
            }
            source.supplementaryViewProvider = { view, _, indexPath in
                view.dequeueConfiguredReusableSupplementary(using: headers, for: indexPath)
            }
            source.reorderingHandlers.canReorderItem = { _ in true }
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
            return view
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
            var snapshot = NSDiffableDataSourceSnapshot<Int, UUID>()
            for section in rep.sections {
                snapshot.appendSections([section.id])
                snapshot.appendItems(section.ids, toSection: section.id)
            }
            // Row contents (playing state, edit mode, selection) may have changed: redraw visible rows.
            snapshot.reconfigureItems(snapshot.itemIdentifiers)
            // First rows: with a label the label block starts at the list top; without one the first
            // cover sits at 142.0 (6.25 below the list top). Edit mode starts at the first cell.
            let top: CGFloat = rep.editing || rep.sections.first?.label != nil ? 0 : L.insetNoLabel
            if collectionView.contentInset.top != top {
                collectionView.contentInset.top = top
            }
            dataSource.apply(snapshot, animatingDifferences: animated)
            // Section labels can change (shuffle on/off hides "Next up: Recommended tracks").
            let headerKey = "\(rep.editing)|" + rep.sections.map { "\($0.id):\($0.label ?? "-")" }.joined(separator: ",")
            guard headerKey != lastHeaderKey else {
                applied = true
                return
            }
            lastHeaderKey = headerKey
            collectionView.collectionViewLayout.invalidateLayout()
            for kind in [UICollectionView.elementKindSectionHeader] {
                for indexPath in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: kind) {
                    if let header = collectionView.supplementaryView(forElementKind: kind, at: indexPath) as? UICollectionViewCell {
                        configureHeader(header, section: indexPath.section)
                    }
                }
            }
            applied = true
        }

        // MARK: Cells

        private func configure(_ cell: UICollectionViewCell, id: UUID) {
            cell.layer.zPosition = 0
            cell.transform = .identity
            cell.layer.shadowOpacity = 0
            cell.backgroundConfiguration = .clear()
            guard let rep, let entry = rep.entries[id] else {
                cell.contentConfiguration = nil
                return
            }
            let editing = rep.editing
            let selected = rep.selected.contains(id)
            cell.contentConfiguration = UIHostingConfiguration {
                QueueRow(entry: entry, editing: editing, selected: selected)
            }
            .margins(.all, 0)
            .minSize(width: 0, height: 0)
            .background { Color.clear }
        }

        private func configureHeader(_ header: UICollectionViewCell, section: Int) {
            header.backgroundConfiguration = .clear()
            guard let rep, rep.sections.indices.contains(section), let label = rep.sections[section].label else {
                header.contentConfiguration = nil
                return
            }
            let first = section == 0
            header.contentConfiguration = UIHostingConfiguration {
                QueueSectionLabel(text: label, first: first)
            }
            .margins(.all, 0)
            .minSize(width: 0, height: 0)
            .background { Color.clear }
        }

        func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                            referenceSizeForHeaderInSection section: Int) -> CGSize {
            guard let rep, !rep.editing, rep.sections.indices.contains(section), rep.sections[section].label != nil else {
                return .zero
            }
            let height = section == 0 ? L.firstDividerY + L.blockBelowDivider : L.blockBelowDivider
            return CGSize(width: QueueValues.Sheet.width, height: height)
        }

        // MARK: Taps

        func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            collectionView.deselectItem(at: indexPath, animated: false)
            // A tap on the handle is not a row tap.
            if let touchDown, touchDown.x >= R.handleTouchMinX && touchDown.x <= R.handleTouchMaxX { return }
            guard let id = dataSource?.itemIdentifier(for: indexPath) else { return }
            rep?.onTap(id)
        }

        // MARK: Load more

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let rep, !moving else { return }
            let count = rep.sections.reduce(0) { $0 + $1.ids.count }
            let remaining = scrollView.contentSize.height - (scrollView.contentOffset.y + scrollView.bounds.height)
            if remaining < CGFloat(L.loadMoreWithin) * R.pitch && nearEndRequestedAt != count {
                nearEndRequestedAt = count
                rep.onNearEnd()
            }
        }

        // MARK: Drag by the handle

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if let view = collectionView { touchDown = touch.location(in: view) }
            return true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let view = collectionView, let start = touchDown, !moving else { return false }
            guard start.x >= R.handleTouchMinX && start.x <= R.handleTouchMaxX else { return false }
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
            UIView.animate(withDuration: 0.15) {
                cell.transform = CGAffineTransform(scaleX: R.liftScale, y: R.liftScale)
                cell.layer.shadowOpacity = R.liftShadowOpacity
            }
        }

        private func finishMove() {
            moving = false
            movingID = nil
            if let cell = liftedCell {
                UIView.animate(withDuration: 0.2, animations: {
                    cell.transform = .identity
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
            let order = transaction.finalSnapshot.itemIdentifiers
            guard let to = order.firstIndex(of: id) else { return }
            rep?.onMove(id, to)
        }
    }
}

/// One row of the Queue sheet (Queue / QueueEdit boards), in a 386 x 61.5 cell, cover centred.
struct QueueRow: View {
    let entry: QueueEntry
    let editing: Bool
    let selected: Bool

    private typealias R = QueueValues.Rows

    var body: some View {
        let textX = editing ? R.textXEdit : R.textX
        let textWidth = QueueValues.Sheet.width - textX - (editing ? R.textRightEdit : R.textRight)
        let coverTop = R.coverInCell
        ZStack(alignment: .topLeading) {
            Color.clear
            if editing {
                Group {
                    if selected {
                        ZStack {
                            Circle().fill(QueueValues.accent)
                            CheckShape.selection
                                .stroke(HomeValues.Colours.screenBase,
                                        style: StrokeStyle(lineWidth: R.checkStroke * R.checkSize / 24, lineCap: .round, lineJoin: .round))
                                .frame(width: R.checkSize, height: R.checkSize)
                        }
                        .frame(width: R.selectedSize, height: R.selectedSize)
                        .offset(x: R.selectedX, y: coverTop + (R.coverSize - R.selectedSize) / 2)
                    } else {
                        Circle()
                            .strokeBorder(R.ringColour, lineWidth: R.ringStroke)
                            .frame(width: R.ringSize, height: R.ringSize)
                            .offset(x: R.ringX, y: coverTop + (R.coverSize - R.ringSize) / 2)
                    }
                }
                .accessibilityHidden(true)
            }
            CoverArt(url: entry.song?.artworkURL, size: R.coverSize)
                .clipShape(.rect(cornerRadius: R.coverRadius))
                .offset(x: editing ? R.coverXEdit : R.coverX, y: coverTop)
            Text(entry.title)
                .font(.system(size: R.titleSize))
                .foregroundStyle(HomeValues.Colours.textMain)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: textWidth, height: R.titleLineHeight, alignment: .leading)
                .offset(x: textX, y: coverTop + R.titleDY)
            QueueSubtitle(song: entry.song, fallback: "")
                .frame(width: textWidth, height: R.subtitleLineHeight, alignment: .leading)
                .clipped()
                .offset(x: textX, y: coverTop + R.subtitleDY)
            DragHandleShape()
                .stroke(HomeValues.Colours.textMain, style: StrokeStyle(lineWidth: R.handleStroke, lineCap: .round))
                .frame(width: R.handleSize, height: R.handleSize)
                .offset(x: R.handleX, y: coverTop + R.handleDY)
                .accessibilityLabel(QueueStrings.dragHandle)
        }
        .frame(width: QueueValues.Sheet.width, height: R.pitch, alignment: .topLeading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(editing && selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// "Next in queue" / "Next up: Recommended tracks" with the divider above it.
struct QueueSectionLabel: View {
    let text: String
    /// The first block starts 14.4 above its divider (list top 128, divider 142.4).
    let first: Bool

    private typealias L = QueueValues.List

    var body: some View {
        let dividerY = first ? L.firstDividerY : 0
        ZStack(alignment: .topLeading) {
            Color.clear
            L.divider
                .frame(width: QueueValues.Sheet.width, height: 1)
                .offset(y: dividerY)
            Text(text)
                .font(.system(size: L.labelSize))
                .foregroundStyle(HomeValues.Colours.textMain.opacity(L.labelOpacity))
                .lineLimit(1)
                .frame(height: L.labelLineHeight, alignment: .leading)
                .offset(x: QueueValues.Header.titleX, y: dividerY + L.labelBelowDivider)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(width: QueueValues.Sheet.width, height: dividerY + L.blockBelowDivider, alignment: .topLeading)
    }
}
