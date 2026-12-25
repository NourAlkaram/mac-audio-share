// Streams a click track so receivers can be tested without a Mac.
// Usage: audioshare-dev [code] [port] [delayMs] [driftPpm]
// driftPpm makes the audio run slow against the clock, as real sound hardware does.
import AudioShareCore
import Foundation

let args = CommandLine.arguments
let code = args.count > 1 ? args[1] : "TEST22"
let port = args.count > 2 ? Int(args[2])! : 8730
let delay = args.count > 3 ? Double(args[3])! : 400
let drift = args.count > 4 ? Double(args[4])! : 0

let server = StreamServer(code: code)
let bound = try server.start(ports: port...port)
let broadcaster = Broadcaster(server: server, delayMs: delay)
let rate = 48000.0
let ring = AudioRing(sampleRate: rate)
broadcaster.start(ring)

let origin = SharedClock.nowMs()
print("listening \(bound) origin \(origin)")
fflush(stdout)

let block = 480
var samples = [Float](repeating: 0, count: block * 2)
while true {
    let due = origin + Double(ring.written) * 1000 / rate * (1 + drift / 1e6)
    let wait = due - SharedClock.nowMs()
    if wait > 0 { usleep(UInt32(wait * 1000)) }
    ClickTrack.fill(&samples, firstFrame: ring.written, frames: block, sampleRate: rate)
    ring.write(samples, frames: block, timeMs: due)
}
