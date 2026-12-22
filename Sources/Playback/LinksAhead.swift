import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Knows which songs are on screen. When the list is still, the first ones without a link get one,
/// so a tap doesn't wait for it; a touched song gets its link at once.
@MainActor
final class LinksAhead {
    static let shared = LinksAhead()

    final class Row {
        var videoID = ""
        var frame = CGRect.null
        fileprivate var hasMoved = true
        fileprivate var moved = 0
    }

    weak var player: Player?
    private var rows: [ObjectIdentifier: Row] = [:]
    private var lastChange = ContinuousClock.now
    private var moves = 0
    private var waiting: Task<Void, Never>?

    /// The part of the screen between the top edge and the mini player.
    private static let area = CGRect(x: 0, y: 90, width: HomeValues.canvasWidth, height: HomeValues.canvasHeight - 220)

    func appeared(_ row: Row) {
        rows[ObjectIdentifier(row)] = row
        changed(row)
    }

    func disappeared(_ row: Row) {
        rows[ObjectIdentifier(row)] = nil
    }

    func changed(_ row: Row) {
        row.hasMoved = true
        check()
    }

    /// Looks again once nothing has moved for a moment.
    func check() {
        lastChange = .now
        guard waiting == nil else { return }
        waiting = Task {
            let still = Duration.seconds(LinksAheadRules.stillFor)
            while ContinuousClock.now - lastChange < still {
                try? await Task.sleep(for: still - (ContinuousClock.now - lastChange))
            }
            waiting = nil
            listIsStill()
        }
    }

    private func listIsStill() {
        moves += 1
        for row in rows.values where row.hasMoved {
            row.moved = moves
            row.hasMoved = false
        }
        let visible = rows.values.filter { Self.area.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
        player?.prepareLinks(visible.map { .init(videoID: $0.videoID, y: $0.frame.minY, moved: $0.moved) })
    }

    fileprivate func touched(at point: CGPoint) {
        guard Self.area.contains(point),
              let row = rows.values.filter({ $0.frame.contains(point) }).max(by: { $0.moved < $1.moved }) else { return }
        player?.prepareTouched(row.videoID)
    }
}

/// Watches where a finger rests, for `LinksAhead`. It never recognises anything, so buttons,
/// scrolling and menus work as if it weren't there.
final class TouchWatcher: UIGestureRecognizer {
    private var start = CGPoint.zero
    private var resting: Task<Void, Never>?

    static func make() -> TouchWatcher {
        let watcher = TouchWatcher(target: nil, action: nil)
        watcher.cancelsTouchesInView = false
        watcher.delaysTouchesBegan = false
        watcher.delaysTouchesEnded = false
        return watcher
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        resting?.cancel()
        guard let window = view as? UIWindow, window.rootViewController?.presentedViewController == nil,
              numberOfTouches == 1, let touch = touches.first else { return }
        let point = touch.location(in: window)
        start = point
        resting = Task {
            try? await Task.sleep(for: .seconds(LinksAheadRules.touchFor))
            guard !Task.isCancelled else { return }
            LinksAhead.shared.touched(at: point)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let point = touches.first?.location(in: view) else { return }
        if hypot(point.x - start.x, point.y - start.y) > 8 { resting?.cancel() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        end()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        end()
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    /// The tap itself asks for the link from here on.
    private func end() {
        resting?.cancel()
        state = .failed
    }
}

private struct LinkAheadRow: ViewModifier {
    let videoID: String
    @State private var row = LinksAhead.Row()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                row.frame = frame
                LinksAhead.shared.changed(row)
            }
            .onAppear {
                row.videoID = videoID
                LinksAhead.shared.appeared(row)
            }
            .onDisappear { LinksAhead.shared.disappeared(row) }
            .onChange(of: videoID) { _, new in
                row.videoID = new
                LinksAhead.shared.changed(row)
            }
    }
}

extension View {
    /// A song row that plays on tap: its link is fetched ahead while it is on screen.
    func linkAhead(_ videoID: String) -> some View {
        modifier(LinkAheadRow(videoID: videoID))
    }
}
