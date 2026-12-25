import Dispatch
import Foundation

/// Cuts captured audio into 20 ms packets stamped with the moment they must be heard,
/// and hands them to the server.
public final class Broadcaster: @unchecked Sendable {
    private let server: StreamServer
    private let queue = DispatchQueue(label: "audioshare.broadcast", qos: .userInteractive)
    // Everything below is only touched on `queue`.
    private var timer: DispatchSourceTimer?
    private var ring: AudioRing?
    private var clock = StreamClock(sampleRate: 48000)
    private var nextFrame = 0
    private var anchorCursor = 0
    private var scratch: [Float] = []
    private var delayMs: Double

    public init(server: StreamServer, delayMs: Double) {
        self.server = server
        self.delayMs = delayMs
    }

    public func setDelay(_ ms: Double) { queue.async { self.delayMs = ms } }

    public func start(_ ring: AudioRing) {
        queue.async {
            self.timer?.cancel()
            self.ring = ring
            self.clock = StreamClock(sampleRate: ring.sampleRate)
            self.nextFrame = 0
            self.anchorCursor = 0
            let t = DispatchSource.makeTimerSource(flags: .strict, queue: self.queue)
            t.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(1))
            t.setEventHandler { [weak self] in self?.tick() }
            t.resume()
            self.timer = t
        }
    }

    public func stop() {
        queue.sync {
            timer?.cancel()
            timer = nil
            ring = nil
        }
    }

    private func tick() {
        guard let ring else { return }
        ring.drainAnchors(&anchorCursor) { clock.observe(frame: $0.frame, timeMs: $0.timeMs) }
        let chunk = Int(ring.sampleRate / 50)
        let written = ring.written
        // After a long stall, old audio is past its play time; don't flood the network with it.
        if written - nextFrame > Int(ring.sampleRate / 2) { nextFrame = written - chunk }
        if scratch.count != chunk * 2 { scratch = [Float](repeating: 0, count: chunk * 2) }
        while written - nextFrame >= chunk, let captured = clock.timeMs(ofFrame: nextFrame) {
            let packet = AudioPacket(sampleRate: Int(ring.sampleRate), firstFrame: nextFrame, playAtMs: captured + delayMs)
            let bytes = scratch.withUnsafeMutableBufferPointer { buf in
                ring.read(from: nextFrame, frames: chunk, into: buf.baseAddress!)
                return packet.encode(UnsafeBufferPointer(buf))
            }
            server.broadcast(bytes)
            nextFrame += chunk
        }
    }
}
