import Atomics

/// Single-writer ring of interleaved stereo Float32 frames, plus timestamps for them.
///
/// The writer is the real-time audio thread, so writing never locks or allocates.
/// Frames are addressed by absolute index, counting from 0 when the ring was created.
public final class AudioRing: @unchecked Sendable {
    public struct Anchor {
        public var frame: Int
        public var timeMs: Double
    }

    public let sampleRate: Double
    public let capacity: Int
    private let samples: UnsafeMutablePointer<Float>
    private let anchors: UnsafeMutablePointer<Anchor>
    private let anchorCapacity = 4096
    private let writtenFrames = ManagedAtomic<Int>(0)
    private let writtenAnchors = ManagedAtomic<Int>(0)

    /// `capacity` must be a power of two. The default holds 2.7 s at 192 kHz.
    public init(sampleRate: Double, capacity: Int = 1 << 19) {
        precondition(capacity > 0 && capacity & (capacity - 1) == 0)
        self.sampleRate = sampleRate
        self.capacity = capacity
        samples = .allocate(capacity: capacity * 2)
        samples.initialize(repeating: 0, count: capacity * 2)
        anchors = .allocate(capacity: anchorCapacity)
        anchors.initialize(repeating: Anchor(frame: 0, timeMs: 0), count: anchorCapacity)
    }

    deinit {
        samples.deallocate()
        anchors.deallocate()
    }

    /// Number of frames written so far, i.e. the index of the next frame.
    public var written: Int { writtenFrames.load(ordering: .acquiring) }

    /// Appends frames, the first of which was captured at `timeMs` on the shared clock.
    public func write(_ source: UnsafePointer<Float>, frames: Int, timeMs: Double) {
        let start = writtenFrames.load(ordering: .relaxed)
        let mask = capacity - 1
        for i in 0..<frames {
            let slot = ((start + i) & mask) * 2
            samples[slot] = source[i * 2]
            samples[slot + 1] = source[i * 2 + 1]
        }
        let a = writtenAnchors.load(ordering: .relaxed)
        anchors[a % anchorCapacity] = Anchor(frame: start, timeMs: timeMs)
        writtenFrames.store(start + frames, ordering: .releasing)
        writtenAnchors.store(a + 1, ordering: .releasing)
    }

    /// Copies frames out. Anything not yet written, or already overwritten, reads as silence.
    public func read(from first: Int, frames: Int, into out: UnsafeMutablePointer<Float>) {
        let end = written
        let mask = capacity - 1
        for i in 0..<frames {
            let f = first + i
            if f >= 0, f < end, f >= end - capacity {
                let slot = (f & mask) * 2
                out[i * 2] = samples[slot]
                out[i * 2 + 1] = samples[slot + 1]
            } else {
                out[i * 2] = 0
                out[i * 2 + 1] = 0
            }
        }
    }

    /// Visits timestamps recorded since `cursor`, advancing it.
    func drainAnchors(_ cursor: inout Int, _ body: (Anchor) -> Void) {
        let end = writtenAnchors.load(ordering: .acquiring)
        cursor = max(cursor, end - anchorCapacity / 2)
        while cursor < end {
            body(anchors[cursor % anchorCapacity])
            cursor += 1
        }
    }
}
