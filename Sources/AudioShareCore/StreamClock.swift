import Dispatch

/// The one clock everything is scheduled against: this machine's monotonic time in ms.
/// On macOS it is the same timebase as Core Audio host time.
public enum SharedClock {
    public static func nowMs() -> Double {
        Double(DispatchTime.now().uptimeNanoseconds) / 1e6
    }
}

/// Maps frame indexes to capture times, smoothing out timestamp jitter.
public struct StreamClock {
    public let sampleRate: Double
    /// Time of (hypothetical) frame 0, given the nominal sample rate.
    private var originMs: Double?
    private static let smoothing = 0.05
    private static let jumpMs = 20.0

    public init(sampleRate: Double) { self.sampleRate = sampleRate }

    public mutating func observe(frame: Int, timeMs: Double) {
        let measured = timeMs - Double(frame) * 1000 / sampleRate
        guard let origin = originMs, abs(measured - origin) < Self.jumpMs else {
            originMs = measured
            return
        }
        originMs = origin + (measured - origin) * Self.smoothing
    }

    public func timeMs(ofFrame frame: Int) -> Double? {
        originMs.map { $0 + Double(frame) * 1000 / sampleRate }
    }
}
