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
    /// The topmost visible row changed (the pinned label follows its section).
    let onTopRow: (UUID?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> QueueListContainer {
        context.coordinator.make(self)
    }

    func updateUIView(_ view: QueueListContainer, context: Context) {
        context.coordinator.update(self)
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDelegateFlowLayout, UIGestureRecognizerDelegate {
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
        private var lastTopRow: UUID??

        func make(_ rep: QueueListView) -> QueueListContainer {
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
            view.contentInset.bottom = L.insetBottom
            view.delegate = self
            collectionView = view
            let container = QueueListContainer(collectionView: view)
            self.container = container

            let cells = UICollectionView.CellRegistration<UICollectionViewCell, UUID> { [weak self] cell, _, id in
                self?.configure(cell, id: id)
            }
            let source = UICollectionViewDiffableDataSource<Int, UUID>(collectionView: view) { view, indexPath, id in
                view.dequeueConfiguredReusableCell(using: cells, for: indexPath, item: id)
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
            // One section: the labels are a pinned header outside the list (0.14.1).
            var snapshot = NSDiffableDataSourceSnapshot<Int, UUID>()
            snapshot.appendSections([0])
            snapshot.appendItems(rep.sections.flatMap(\.ids), toSection: 0)
            // Row contents (playing state, edit mode, selection) may have changed: redraw visible rows.
            snapshot.reconfigureItems(snapshot.itemIdentifiers)
            // First cover 12 below the scroll top (the cell has 7.75 above its cover); edit mode keeps
            // its board geometry (first cell at the list top).
            let top: CGFloat = rep.editing ? 0 : L.toFirstCover - R.coverInCell
            if collectionView.contentInset.top != top {
                collectionView.contentInset.top = top
                collectionView.contentOffset.y = -top
            }
            container?.edgesFade = !rep.editing
            dataSource.apply(snapshot, animatingDifferences: animated)
            applied = true
            reportTopRow()
        }

        /// The topmost row that is visible below the top fade.
        private func reportTopRow() {
            guard let collectionView, let dataSource else { return }
            let lineY = collectionView.contentOffset.y + L.edgeFade
            let top = collectionView.indexPathsForVisibleItems
                .compactMap { ip in collectionView.layoutAttributesForItem(at: ip).map { (ip, $0.frame) } }
                .filter { $0.1.maxY > lineY }
                .min { $0.1.minY < $1.1.minY }
                .flatMap { dataSource.itemIdentifier(for: $0.0) }
            let id = top ?? dataSource.snapshot().itemIdentifiers.first
            guard lastTopRow != .some(id) else { return }
            lastTopRow = .some(id)
            rep?.onTopRow(id)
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
            reportTopRow()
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
                .offset(x: textX, y: coverTop + R.titleDY + QueueText.rowTitle)
            QueueSubtitle(song: entry.song, fallback: "")
                .frame(width: textWidth, height: R.subtitleLineHeight, alignment: .leading)
                .clipped()
                .offset(x: textX, y: coverTop + R.subtitleDY + QueueText.rowSubtitle)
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

/// Holds the list and its edges (0.14.1): rows fade out over 11.5 pt at the top and bottom (alpha
/// mask on the list's host view, which does not scroll) and are blurred progressively there (thin
/// dark material masked by the same gradient, above the list). Edit mode: no fade (board).
final class QueueListContainer: UIView {
    private let host = UIView()
    private let fadeMask = CAGradientLayer()
    private let topBlur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
    private let bottomBlur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
    private let topBlurMask = GradientView()
    private let bottomBlurMask = GradientView()
    private let collectionView: UICollectionView

    var edgesFade = true {
        didSet {
            guard edgesFade != oldValue else { return }
            setNeedsLayout()
        }
    }

    init(collectionView: UICollectionView) {
        self.collectionView = collectionView
        super.init(frame: .zero)
        backgroundColor = .clear
        host.backgroundColor = .clear
        addSubview(host)
        host.addSubview(collectionView)
        for (blur, mask, fromTop) in [(topBlur, topBlurMask, true), (bottomBlur, bottomBlurMask, false)] {
            blur.isUserInteractionEnabled = false
            mask.gradient.colors = [UIColor.black.cgColor, UIColor.clear.cgColor]
            mask.gradient.startPoint = CGPoint(x: 0.5, y: fromTop ? 0 : 1)
            mask.gradient.endPoint = CGPoint(x: 0.5, y: fromTop ? 1 : 0)
            blur.mask = mask
            addSubview(blur)
        }
        fadeMask.colors = [UIColor.clear.cgColor, UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        host.frame = bounds
        collectionView.frame = host.bounds
        let band = QueueValues.List.edgeFade
        topBlur.frame = CGRect(x: 0, y: 0, width: bounds.width, height: band)
        bottomBlur.frame = CGRect(x: 0, y: bounds.height - band, width: bounds.width, height: band)
        topBlurMask.frame = topBlur.bounds
        bottomBlurMask.frame = bottomBlur.bounds
        topBlur.isHidden = !edgesFade
        bottomBlur.isHidden = !edgesFade
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if edgesFade, bounds.height > 2 * band {
            let f = band / bounds.height
            fadeMask.frame = host.bounds
            fadeMask.locations = [0, NSNumber(value: Double(f)), NSNumber(value: Double(1 - f)), 1]
            host.layer.mask = fadeMask
        } else {
            host.layer.mask = nil
        }
        CATransaction.commit()
    }
}

/// A view whose layer is a gradient (used as a blur view's mask).
final class GradientView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    var gradient: CAGradientLayer { layer as! CAGradientLayer }
}
