import AVFoundation
import MediaToolbox
import Synchronization

/// Turns a song's bass down and up while it plays, for the DJ (0.47.0). Sits in the player item's audio
/// mix, so it only works for songs that play from a file on the phone.
final class BassFilter: @unchecked Sendable {
    /// Below this the bass goes; two gentle filters in a row, so nothing clicks while it changes.
    static let below: Double = 250
    /// The way to a new value takes about this long, in seconds.
    static let glide: Double = 0.02

    private struct Channel {
        var low1: Float = 0
        var low2: Float = 0
    }

    /// Set from the app, read by the sound's own thread.
    private let wanted = Atomic<UInt32>(Float(1).bitPattern)
    /// iOS has asked it for sound in a form it can work on.
    private let works = Atomic<Bool>(false)
    var isWorking: Bool { works.load(ordering: .relaxed) }
    // Only the sound's own thread, after `prepare`.
    private var gain: Float = 1
    private var channels: [Channel] = []
    private var share: Float = 0
    private var step: Float = 1
    private var isUsable = false

    /// In dB; 0: as recorded.
    func set(decibels: Double) {
        // Each of the two filters does half.
        wanted.store(Float(pow(10, decibels / 40)).bitPattern, ordering: .relaxed)
    }

    /// The mix to put on the song's item, before it plays. nil: iOS gave no tap. A song's file has one track,
    /// number 1; if it ever had another, `isWorking` stays false.
    func mix(track: CMPersistentTrackID = 1) -> AVAudioMix? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(self).toOpaque(),
            init: { _, info, storage in storage.pointee = info },
            finalize: { tap in Unmanaged<BassFilter>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
            prepare: { tap, _, format in BassFilter.of(tap).prepare(format.pointee) },
            unprepare: nil,
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut)
                guard status == noErr else { return }
                BassFilter.of(tap).work(on: buffers, frames: framesOut.pointee)
            })
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects, &tap)
        guard status == noErr, let tap else {
            Unmanaged.passUnretained(self).release()
            return nil
        }
        let input = AVMutableAudioMixInputParameters()
        input.trackID = track
        input.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [input]
        return mix
    }

    private static func of(_ tap: MTAudioProcessingTap) -> BassFilter {
        Unmanaged<BassFilter>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    }

    private func prepare(_ format: AudioStreamBasicDescription) {
        isUsable = format.mFormatID == kAudioFormatLinearPCM && format.mFormatFlags & kAudioFormatFlagIsFloat != 0
            && format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0 && format.mBitsPerChannel == 32
        channels = Array(repeating: Channel(), count: Int(format.mChannelsPerFrame))
        share = Float(1 - exp(-2 * .pi * Self.below / format.mSampleRate))
        step = Float(1 - exp(-1 / (Self.glide * format.mSampleRate)))
        gain = Float(bitPattern: wanted.load(ordering: .relaxed))
        works.store(isUsable, ordering: .relaxed)
    }

    private func work(on list: UnsafeMutablePointer<AudioBufferList>, frames: CMItemCount) {
        let target = Float(bitPattern: wanted.load(ordering: .relaxed))
        guard isUsable else { return }
        // As recorded: nothing is touched, only the filters keep up.
        let isIdle = target == 1 && gain > 0.9999
        let first = gain
        for (index, buffer) in UnsafeMutableAudioBufferListPointer(list).enumerated() where index < channels.count {
            guard let samples = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            var channel = channels[index]
            var level = first
            for frame in 0..<min(frames, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size) {
                let sample = samples[frame]
                level += (target - level) * step
                channel.low1 += (sample - channel.low1) * share
                let once = sample - (1 - level) * channel.low1
                channel.low2 += (once - channel.low2) * share
                if !isIdle { samples[frame] = once - (1 - level) * channel.low2 }
            }
            channels[index] = channel
            gain = level
        }
        if isIdle { gain = 1 }
    }
}
