import NIOCore

/// Wire format, little endian: u32 sample rate, u32 frame count, f64 index of the first
/// frame, f64 time in ms at which it must be heard, then interleaved stereo Int16.
public struct AudioPacket {
    public static let headerBytes = 24
    public var sampleRate: Int
    public var firstFrame: Int
    public var playAtMs: Double

    public init(sampleRate: Int, firstFrame: Int, playAtMs: Double) {
        self.sampleRate = sampleRate
        self.firstFrame = firstFrame
        self.playAtMs = playAtMs
    }

    public func encode(_ samples: UnsafeBufferPointer<Float>) -> ByteBuffer {
        var b = ByteBufferAllocator().buffer(capacity: Self.headerBytes + samples.count * 2)
        b.writeInteger(UInt32(sampleRate), endianness: .little)
        b.writeInteger(UInt32(samples.count / 2), endianness: .little)
        b.writeInteger(Double(firstFrame).bitPattern, endianness: .little)
        b.writeInteger(playAtMs.bitPattern, endianness: .little)
        for s in samples {
            // NaN fails both comparisons in min/max unpredictably, so treat it as silence.
            let v = s.isFinite ? max(-1, min(1, s)) : 0
            b.writeInteger(Int16((v * 32767).rounded()), endianness: .little)
        }
        return b
    }
}
