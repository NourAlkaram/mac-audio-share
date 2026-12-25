import Foundation

/// A 10 ms, 1 kHz click every second. Makes timing differences between devices obvious.
public enum ClickTrack {
    public static func fill(_ out: UnsafeMutablePointer<Float>, firstFrame: Int, frames: Int, sampleRate: Double) {
        let period = Int(sampleRate)
        let length = period / 100
        for i in 0..<frames {
            let phase = (firstFrame + i) % period
            var v: Float = 0
            if phase < length {
                let envelope = 1 - Double(phase) / Double(length)
                v = Float(0.6 * envelope * cos(2 * .pi * 1000 * Double(phase) / sampleRate))
            }
            out[i * 2] = v
            out[i * 2 + 1] = v
        }
    }
}
