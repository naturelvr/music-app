import AVFoundation
import Synchronization
import UIKit

/// What the player has to know about a moving cover's video, and its two blurred copies.
struct MovingCoverInfo: Codable, Equatable, Sendable {
    /// Goes up when the copies are made another way.
    static let currentVersion = 1

    var version = Self.currentVersion
    /// Where the video's first picture is on its own clock (not always 0).
    let start: Double
    let duration: Double
    /// Its end doesn't meet its start.
    let jumps: Bool
    /// Size of the blurred copies, and how many pictures each has.
    let width: Int
    let height: Int
    let softCount: Int
    let vividCount: Int
}

/// Reads a moving cover once and makes the blurred copies for behind lyrics and queue (0.46.0).
/// All values from the demos `46-4-moving-lyrics.html` and `46-6-queue.html`. No GPU work: iOS stops that
/// when the app goes to the background.
enum MovingCoverMaker {
    struct Made: Sendable {
        let info: MovingCoverInfo
        let soft: Data
        let vivid: Data
    }

    struct Failed: LocalizedError {
        let errorDescription: String?
    }

    /// Pictures a second that are looked at.
    private static let rate: Double = 12
    /// A longer video isn't a cover.
    private static let longest: Double = 90
    static let size = (width: 60, height: 80)
    /// Pixels of the small picture per point of the player's cover (402 wide).
    private static let pixelsPerPoint: Double = 60.0 / 402
    /// Soft: 60 points, over about one second, dark as the still blurred cover.
    private static let softBlur: Double = 60 * pixelsPerPoint
    private static let softWindow = 13
    private static let softBrightness: Double = 0.6
    /// Vivid, as measured in Spotify: 24 points, x 0.48 + 28 of 255.
    private static let vividBlur: Double = 24 * pixelsPerPoint
    private static let vividScale: Double = 0.48
    private static let vividLift: Double = 28

    // MARK: Away from the shared threads (0.49.0)

    /// `copyNextSampleBuffer` waits for the decoder. All async work in Vela shares as many threads as the phone has
    /// cores: with that many covers waiting (skipping through songs), nothing else went on any more. So reading has
    /// its own threads: one for the first parts, which are needed at once, and one for the copies.
    private static let startQueue = DispatchQueue(label: "moving-cover-starts", qos: .userInitiated)
    private static let copyQueue = DispatchQueue(label: "moving-cover-copies", qos: .utility)

    /// Tells the work on a queue that its song was skipped.
    private final class Stop: Sendable {
        private let isSet = Mutex(false)

        func set() { isSet.withLock { $0 = true } }
        func check() throws { if isSet.withLock({ $0 }) { throw CancellationError() } }
    }

    /// Used by one thread at a time.
    private struct Reading: @unchecked Sendable {
        let reader: AVAssetReader
        let output: AVAssetReaderTrackOutput
        let frameRate: Double

        func begin() throws {
            guard reader.startReading() else { throw reader.error ?? Failed(errorDescription: "can't read the video") }
        }
    }

    private static func on<T: Sendable>(_ queue: DispatchQueue, _ work: @escaping @Sendable (Stop) throws -> T) async throws -> T {
        let stop = Stop()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    continuation.resume(with: Result<T, any Error> {
                        try stop.check()
                        return try work(stop)
                    })
                }
            }
        } onCancel: {
            stop.set()
        }
    }

    // MARK: Making

    /// The video's first seconds alone (0.47.0): they only play, there are no copies.
    static func info(ofStart file: URL, seconds: Double) async throws -> MovingCoverInfo {
        let reading = try await open(file)
        return try await on(startQueue) { _ in
            try reading.begin()
            defer { reading.reader.cancelReading() }
            guard let first = reading.output.copyNextSampleBuffer() else { throw Failed(errorDescription: "the first part has no picture") }
            let time = CMSampleBufferGetPresentationTimeStamp(first).seconds
            return MovingCoverInfo(start: time.isFinite ? time : 0, duration: seconds, jumps: false,
                                   width: 0, height: 0, softCount: 0, vividCount: 0)
        }
    }

    /// What the video shows first, in full size.
    static func firstPicture(of file: URL) async -> UIImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file))
        generator.appliesPreferredTrackTransform = true
        // The first picture isn't always at 0: take the nearest after it.
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
        return (try? await generator.image(at: .zero).image).map { UIImage(cgImage: $0) }
    }

    private static func open(_ file: URL) async throws -> Reading {
        let asset = AVURLAsset(url: file, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw Failed(errorDescription: "no video in the file")
        }
        let frameRate = try await Double(track.load(.nominalFrameRate))
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw Failed(errorDescription: "can't read the video's format") }
        reader.add(output)
        return Reading(reader: reader, output: output, frameRate: frameRate)
    }

    static func make(from file: URL) async throws -> Made {
        let reading = try await open(file)
        return try await on(copyQueue) { stop in try make(reading, stop) }
    }

    private static func make(_ reading: Reading, _ stop: Stop) throws -> Made {
        let reader = reading.reader, output = reading.output, frameRate = reading.frameRate
        try reading.begin()
        defer { reader.cancelReading() }
        var small: [MovingFrames.Picture] = []
        var firstTime: Double?
        var last: Double = 0
        var isReading = true
        while isReading {
            try stop.check()
            isReading = try autoreleasepool { () throws -> Bool in
                guard let sample = output.copyNextSampleBuffer() else { return false }
                let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                guard time.isFinite, let pixels = CMSampleBufferGetImageBuffer(sample) else { return true }
                let first = firstTime ?? time
                firstTime = first
                last = max(last, time)
                guard last - first < longest else { throw Failed(errorDescription: "the video is too long") }
                guard time - first >= Double(small.count) / rate - 0.001 else { return true }
                try small.append(shrunk(pixels))
                return true
            }
        }
        guard reader.status == .completed, let start = firstTime, small.count > 2 else {
            throw reader.error ?? Failed(errorDescription: "the video is too short")
        }

        let vivid = try small.map { try stop.check(); return blurred($0, .vivid) }
        let soft = try small.map { try stop.check(); return blurred($0, .soft) }
        // Evened out over a second, half as many pictures show the same.
        let calm = MovingFrames.thinned(MovingFrames.evened(soft, window: softWindow), to: (soft.count + 1) / 2)
        let info = MovingCoverInfo(start: start, duration: last - start + 1 / (frameRate > 0 ? frameRate : 30),
                                   jumps: MovingLoop.jumps(vivid), width: size.width, height: size.height,
                                   softCount: calm.count, vividCount: vivid.count)
        return Made(info: info,
                    soft: Data(calm.map { levels($0, .soft) }.joined()),
                    vivid: Data(vivid.map { levels($0, .vivid) }.joined()))
    }

    /// Also for still covers (0.47.0). `still` is the soft one that doesn't move.
    static func blurred(_ picture: MovingFrames.Picture, _ style: MovingCoverStyle) -> MovingFrames.Picture {
        MovingFrames.blurred(picture, width: size.width, height: size.height, sigma: style == .vivid ? vividBlur : softBlur)
    }

    static func levels(_ picture: MovingFrames.Picture, _ style: MovingCoverStyle) -> MovingFrames.Picture {
        style == .vivid ? MovingFrames.levels(picture, scale: vividScale, lift: vividLift)
            : MovingFrames.levels(picture, scale: softBrightness, lift: 0)
    }

    private static func shrunk(_ pixels: CVPixelBuffer) throws -> MovingFrames.Picture {
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let address = CVPixelBufferGetBaseAddress(pixels) else { throw Failed(errorDescription: "a picture is empty") }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixels)
        let height = CVPixelBufferGetHeight(pixels)
        let picture = MovingFrames.shrunk(UnsafeRawBufferPointer(start: address, count: bytesPerRow * height),
                                          width: CVPixelBufferGetWidth(pixels), height: height, bytesPerRow: bytesPerRow,
                                          to: size)
        guard !picture.isEmpty else { throw Failed(errorDescription: "the video is too small") }
        return picture
    }
}
