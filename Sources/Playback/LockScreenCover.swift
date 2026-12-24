import MediaPlayer
import UIKit

/// The moving cover on the lock screen (0.48.0), for songs that have one: the player's 3:4 video. Follows the
/// switch "Moving covers"; off in Low Power Mode and with Reduce Motion.
///
/// iOS asks for the first picture and the video only while somebody looks at the lock screen. So a cover that
/// isn't on the phone yet is loaded only then; before that, Apple Music is only asked which album has one.
@MainActor
final class LockScreenCover {
    private(set) var artwork: MPMediaItemAnimatedArtwork?

    private let onChange: @MainActor () -> Void
    private let log: @MainActor @Sendable (String) -> Void
    private var entryID: UUID?
    private var albumKey: String?
    private var search: Task<Void, Never>?

    /// iOS takes the still cover when the first picture comes too late (it doesn't say how late that is).
    /// Slower than this, and it is offered once more as soon as everything is there.
    private nonisolated static let patience: Duration = .seconds(2)
    private static let isSupported = MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys
        .contains(MPNowPlayingInfoProperty3x4AnimatedArtwork)

    init(log: @escaping @MainActor @Sendable (String) -> Void, onChange: @escaping @MainActor () -> Void) {
        self.log = log
        self.onChange = onChange
        log("Lock screen: moving covers \(Self.isSupported ? "" : "not ")supported (\(MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys.count) kinds)")
    }

    private static var isAllowed: Bool {
        isSupported && MovingCoverSettings.isOn && !ProcessInfo.processInfo.isLowPowerModeEnabled
            && !UIAccessibility.isReduceMotionEnabled
    }

    /// The song on the lock screen. `still` is its normal cover, once it is loaded.
    func follow(_ song: MovingCoverSource.Song?, entryID: UUID?, still: @escaping @MainActor @Sendable () -> UIImage?) {
        guard Self.isAllowed, let song, let entryID else {
            search?.cancel()
            self.entryID = nil
            artwork = nil
            return
        }
        guard entryID != self.entryID else { return }
        self.entryID = entryID
        // The same album goes on moving.
        if artwork != nil, let key = song.albumKey, key == albumKey { return }
        albumKey = song.albumKey
        artwork = nil
        search?.cancel()
        search = Task { [log, weak self] in
            let covers = MovingCovers.shared
            if let saved = await covers.saved(song) {
                await self?.offer(saved, entryID)
                return
            }
            // Skipped songs aren't looked for.
            try? await Task.sleep(for: MovingCoverScout.after)
            guard !Task.isCancelled else { return }
            let found = await covers.find(song)
            if let note = found.note { log(note) }
            guard !Task.isCancelled, let id = found.albumID else { return }
            self?.set(Self.make(id: "album-\(id)", picture: { [log, weak self] in
                let asked = ContinuousClock.now
                let start = await covers.start(id)
                if let note = start.note { await log(note) }
                var picture = await covers.firstPicture(id)
                let isOwn = picture != nil
                if picture == nil { picture = await still().flatMap(Self.tall) }
                let took = ContinuousClock.now - asked
                let source = picture == nil ? ", none" : isOwn ? "" : ", from the still cover"
                await log("Lock screen: first picture of album \(id) after \(Self.seconds(took))\(source)")
                if took > Self.patience { await self?.offerAgain(id, entryID) }
                return picture
            }, video: { [log] in await Self.video(id, log) }), for: entryID)
        }
    }

    /// The cover is on the phone.
    private func offer(_ cover: MovingCover, _ entryID: UUID, again: Bool = false) async {
        let id = cover.albumID
        let picture = await MovingCovers.shared.firstPicture(id)
        guard !Task.isCancelled else { return }
        guard let picture else { return log("Lock screen: no first picture of album \(id)") }
        set(Self.make(id: "album-\(id)" + (again ? "-again" : ""), picture: { picture }, video: { [log] in await Self.video(id, log) }),
            for: entryID)
    }

    /// The first picture came late: once the video is there, too, iOS gets both at once.
    private func offerAgain(_ id: Int, _ entryID: UUID) {
        guard entryID == self.entryID else { return }
        search = Task {
            guard await MovingCovers.shared.video(id).file != nil, let picture = await MovingCovers.shared.firstPicture(id),
                  !Task.isCancelled else { return }
            log("Lock screen: album \(id) offered again")
            set(Self.make(id: "album-\(id)-again", picture: { picture }, video: { [log] in await Self.video(id, log) }), for: entryID)
        }
    }

    private func set(_ new: MPMediaItemAnimatedArtwork, for entryID: UUID) {
        guard entryID == self.entryID, Self.isAllowed else { return }
        artwork = new
        onChange()
    }

    private nonisolated static func video(_ id: Int, _ log: @MainActor @Sendable (String) -> Void) async -> URL? {
        let asked = ContinuousClock.now
        let video = await MovingCovers.shared.video(id)
        if let note = video.note { await log(note) }
        let outcome = video.file == nil ? "not there" : "given"
        await log("Lock screen: video of album \(id) \(outcome) after \(seconds(ContinuousClock.now - asked))")
        return video.file
    }

    private nonisolated static func seconds(_ time: Duration) -> String { String(format: "%.1f s", time.milliseconds / 1000) }

    /// iOS calls the handlers off the main thread (see `NowPlaying.makeArtwork`), so they are made outside the actor.
    private nonisolated static func make(id: String, picture: @escaping @Sendable () async -> UIImage?,
                                         video: @escaping @Sendable () async -> URL?) -> MPMediaItemAnimatedArtwork {
        MPMediaItemAnimatedArtwork(artworkID: id, previewImageRequestHandler: { @Sendable _ in await picture() },
                                   videoAssetFileURLRequestHandler: { @Sendable _ in await video() })
    }

    /// The middle of a cover, 3:4 as the video. iOS leaves out anything of another shape.
    private nonisolated static func tall(_ image: UIImage) -> UIImage? {
        guard let full = image.cgImage else { return nil }
        let width = min(full.width, full.height * 3 / 4), height = width * 4 / 3
        return full.cropping(to: CGRect(x: (full.width - width) / 2, y: (full.height - height) / 2, width: width, height: height))
            .map { UIImage(cgImage: $0) }
    }
}
