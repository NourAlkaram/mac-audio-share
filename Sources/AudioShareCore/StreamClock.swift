import Dispatch

/// The one clock everything is scheduled against: this machine's monotonic time in ms.
/// On macOS it is the same timebase as Core Audio host time.
public enum SharedClock {
    public static func nowMs() -> Double {
        Double(DispatchTime.now().uptimeNanoseconds) / 1e6
    }
}

/// Maps frame indexes to capture times, smoothing out timestamp jitter.
///
/// Every device follows this timeline, so it must not move faster than they can follow by
/// resampling (0.2%, see receiver.js); otherwise they all skip audibly.
public struct StreamClock {
    public let sampleRate: Double
    /// Time of (hypothetical) frame 0, given the nominal sample rate.
    private var originMs: Double?
    private var lastFrame = 0
    private var observations = 0
    private var outliers = 0
    private static let settling = 50
    private static let smoothing = 0.05
    /// Fastest correction once settled. Real hardware drifts by well under 0.02%.
    private static let maxSlew = 0.001
    private static let jumpMs = 20.0
    /// How many timestamps in a row must disagree by `jumpMs` before we believe them.
    private static let jumpAfter = 10

    public init(sampleRate: Double) { self.sampleRate = sampleRate }

    public mutating func observe(frame: Int, timeMs: Double) {
        let measured = timeMs - Double(frame) * 1000 / sampleRate
        let elapsedMs = Double(frame - lastFrame) * 1000 / sampleRate
        lastFrame = frame
        guard let origin = originMs else {
            originMs = measured
            observations = 1
            return
        }
        let error = measured - origin
        if abs(error) > Self.jumpMs {
            outliers += 1
            if outliers >= Self.jumpAfter {
                originMs = measured
                observations = 1
                outliers = 0
            }
            return
        }
        outliers = 0
        observations += 1
        if observations <= Self.settling {
            originMs = origin + error / Double(observations)   // plain average to begin with
        } else {
            let limit = Self.maxSlew * elapsedMs
            originMs = origin + max(-limit, min(limit, error * Self.smoothing))
        }
    }

    public func timeMs(ofFrame frame: Int) -> Double? {
        originMs.map { $0 + Double(frame) * 1000 / sampleRate }
    }
}
