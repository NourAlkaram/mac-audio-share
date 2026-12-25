#if os(macOS)
import Atomics
import AudioShareCore
import AudioToolbox
import CoreAudio

struct CaptureError: LocalizedError {
    var errorDescription: String?
    init(_ what: String, _ status: OSStatus? = nil) {
        errorDescription = status.map { "\(what) (error \($0))." } ?? "\(what)."
    }
}

/// Captures everything the Mac plays, using a Core Audio process tap, and optionally plays
/// it back on the Mac's own output after the shared delay.
///
/// While the tap is being read, macOS silences the original sound. That is what lets the
/// Mac's speakers join in time with the other devices instead of running ahead of them.
/// If this app quits or crashes, the tap goes away and normal sound returns.
///
/// `start` and `stop` must be called from one serial queue.
final class SystemAudioCapture: @unchecked Sendable {
    /// Settings and measurements shared with the real-time thread.
    final class Shared: Sendable {
        let delayMs = ManagedAtomic<Int>(400)
        let playOnMac = ManagedAtomic<Bool>(true)
        let clicks = ManagedAtomic<Bool>(false)
        let heardSound = ManagedAtomic<Bool>(false)
        /// How long this Mac's output needs from being handed audio to it being audible.
        let outputLatencyMs = ManagedAtomic<Int>(0)
        /// For diagnosis: 100 × number of input buffers + channels in the last one. 0 if never called.
        let inputLayout = ManagedAtomic<Int>(0)
    }

    private let shared: Shared
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var aggregate = AudioObjectID(kAudioObjectUnknown)
    private var ioProc: AudioDeviceIOProcID?

    init(shared: Shared) { self.shared = shared }
    deinit { stop() }

    /// Starts capturing and returns the ring the audio is written to.
    func start() throws -> AudioRing {
        do { return try startCapture() } catch {
            stop()
            throw error
        }
    }

    private func startCapture() throws -> AudioRing {
        let output = try Self.defaultOutputDevice()
        let outputUID = try Self.string(output, kAudioDevicePropertyDeviceUID)

        // Leaving ourselves out is essential: otherwise our delayed playback would be captured again.
        let ownProcess = try Self.ownProcessObject()
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [ownProcess])
        description.uuid = UUID()
        description.name = "Mac Audio Share"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        try Self.check(AudioHardwareCreateProcessTap(description, &tap), "Couldn’t capture system audio")

        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Mac Audio Share",
            kAudioAggregateDeviceUIDKey: "MacAudioShare-" + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            // Run even while nothing is playing; with auto-start the device waits for the first sound.
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        try Self.check(AudioHardwareCreateAggregateDevice(settings as CFDictionary, &aggregate),
                       "Couldn’t use the current sound output")

        var rate = 0.0
        try Self.get(aggregate, kAudioDevicePropertyNominalSampleRate, &rate)
        guard rate > 0 else { throw CaptureError("The current sound output reports no sample rate") }

        let latencyMs = Double(Self.outputLatencyFrames(output)) * 1000 / rate
        shared.outputLatencyMs.store(Int(latencyMs.rounded(.up)), ordering: .relaxed)
        shared.heardSound.store(false, ordering: .relaxed)
        shared.inputLayout.store(0, ordering: .relaxed)

        let ring = AudioRing(sampleRate: rate)
        let renderer = Renderer(ring: ring, shared: shared, latencyMs: latencyMs)
        try Self.check(AudioDeviceCreateIOProcIDWithBlock(&ioProc, aggregate, nil) { _, input, inputTime, output, outputTime in
            renderer.process(input: input, inputTime: inputTime.pointee.mHostTime,
                             output: output, outputTime: outputTime.pointee.mHostTime)
        }, "Couldn’t read system audio")
        try Self.check(AudioDeviceStart(aggregate, ioProc), "Couldn’t start capturing system audio")
        return ring
    }

    func stop() {
        if let ioProc {
            AudioDeviceStop(aggregate, ioProc)
            AudioDeviceDestroyIOProcID(aggregate, ioProc)
        }
        ioProc = nil
        if aggregate != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregate) }
        aggregate = AudioObjectID(kAudioObjectUnknown)
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        tap = AudioObjectID(kAudioObjectUnknown)
    }

    // MARK: Core Audio properties

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func check(_ status: OSStatus, _ what: String) throws {
        if status != noErr { throw CaptureError(what, status) }
    }

    private static func get<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                               scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, _ value: inout T) throws {
        var address = address(selector, scope)
        var size = UInt32(MemoryLayout<T>.size)
        try check(AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value), "Couldn’t read sound settings")
    }

    private static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> String {
        var address = address(selector)
        var size = UInt32(MemoryLayout<CFString?>.size)
        var value: Unmanaged<CFString>?
        try check(AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value), "Couldn’t read sound settings")
        guard let value else { throw CaptureError("Couldn’t read sound settings") }
        return value.takeRetainedValue() as String
    }

    static func defaultOutputDevice() throws -> AudioObjectID {
        var device = AudioObjectID(kAudioObjectUnknown)
        try get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, &device)
        guard device != kAudioObjectUnknown else { throw CaptureError("This Mac has no sound output") }
        return device
    }

    private static func ownProcessObject() throws -> AudioObjectID {
        var address = address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var pid = getpid()
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        try check(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                             UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object),
                  "Couldn’t identify this app to the sound system")
        guard object != kAudioObjectUnknown else { throw CaptureError("Couldn’t identify this app to the sound system") }
        return object
    }

    private static func outputLatencyFrames(_ device: AudioObjectID) -> UInt32 {
        var deviceLatency: UInt32 = 0, streamLatency: UInt32 = 0
        try? get(device, kAudioDevicePropertyLatency, scope: kAudioObjectPropertyScopeOutput, &deviceLatency)
        var streams = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        if AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &size) == noErr, size > 0 {
            var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
            if AudioObjectGetPropertyData(device, &streams, 0, nil, &size, &ids) == noErr, let first = ids.first {
                try? get(first, kAudioStreamPropertyLatency, &streamLatency)
            }
        }
        return deviceLatency + streamLatency
    }
}

/// The real-time part. No locks, no allocation.
private final class Renderer: @unchecked Sendable {
    private let ring: AudioRing
    private let shared: SystemAudioCapture.Shared
    private let latencyMs: Double
    private let maxFrames = 16384
    private let scratch: UnsafeMutablePointer<Float>
    /// How many frames local playback runs behind capture.
    private var lag: Int?

    init(ring: AudioRing, shared: SystemAudioCapture.Shared, latencyMs: Double) {
        self.ring = ring
        self.shared = shared
        self.latencyMs = latencyMs
        scratch = .allocate(capacity: maxFrames * 2)
        scratch.initialize(repeating: 0, count: maxFrames * 2)
    }

    deinit { scratch.deallocate() }

    private static func ms(_ hostTime: UInt64) -> Double { Double(AudioConvertHostTimeToNanos(hostTime)) / 1e6 }

    func process(input: UnsafePointer<AudioBufferList>, inputTime: UInt64,
                 output: UnsafeMutablePointer<AudioBufferList>, outputTime: UInt64) {
        let first = ring.written
        capture(input, timeMs: Self.ms(inputTime), first: first)
        play(output, captureStart: first, gapMs: Self.ms(outputTime) - Self.ms(inputTime))
    }

    private func capture(_ list: UnsafePointer<AudioBufferList>, timeMs: Double, first: Int) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        // Inputs of the output device itself, such as a headset microphone, come first; the tap is last.
        shared.inputLayout.store(buffers.count * 100 + Int(buffers.last?.mNumberChannels ?? 0), ordering: .relaxed)
        guard let tap = buffers.last, tap.mNumberChannels == 2,
              let samples = tap.mData?.assumingMemoryBound(to: Float.self) else { return }
        let frames = min(Int(tap.mDataByteSize) / 8, maxFrames)
        if shared.clicks.load(ordering: .relaxed) {
            ClickTrack.fill(scratch, firstFrame: first, frames: frames, sampleRate: ring.sampleRate)
            ring.write(scratch, frames: frames, timeMs: timeMs)
        } else {
            ring.write(samples, frames: frames, timeMs: timeMs)
        }
        if !shared.heardSound.load(ordering: .relaxed) {
            for i in 0..<(frames * 2) where samples[i] != 0 {
                shared.heardSound.store(true, ordering: .relaxed)
                break
            }
        }
    }

    private func play(_ list: UnsafeMutablePointer<AudioBufferList>, captureStart: Int, gapMs: Double) {
        let buffers = UnsafeMutableAudioBufferListPointer(list)
        for b in buffers { if let data = b.mData { memset(data, 0, Int(b.mDataByteSize)) } }
        guard shared.playOnMac.load(ordering: .relaxed), let firstBuffer = buffers.first, firstBuffer.mNumberChannels > 0 else { return }
        let frames = min(Int(firstBuffer.mDataByteSize) / (4 * Int(firstBuffer.mNumberChannels)), maxFrames)

        // The first output frame is heard at outputTime + latency and must carry what was
        // captured `delay` earlier. Capture and playback share a clock, so this stays constant;
        // it is only recomputed when it moves by more than timestamp jitter.
        let delay = Double(shared.delayMs.load(ordering: .relaxed))
        let wanted = max(frames, Int((delay - latencyMs - gapMs) * ring.sampleRate / 1000))
        if lag.map({ abs($0 - wanted) > Int(ring.sampleRate / 500) }) ?? true { lag = wanted }
        ring.read(from: captureStart - (lag ?? wanted), frames: frames, into: scratch)

        // Stereo goes to the first two channels, however the device lays them out.
        var channel = 0
        for b in buffers {
            guard channel < 2, let data = b.mData?.assumingMemoryBound(to: Float.self) else { return }
            let stride = Int(b.mNumberChannels)
            for c in 0..<min(stride, 2 - channel) {
                for i in 0..<frames { data[i * stride + c] = scratch[i * 2 + channel + c] }
            }
            channel += stride
        }
    }
}
#endif
