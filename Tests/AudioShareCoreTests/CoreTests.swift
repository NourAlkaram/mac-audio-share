import XCTest
@testable import AudioShareCore

final class CoreTests: XCTestCase {
    func testRingReturnsWrittenFramesAndSilenceElsewhere() {
        let ring = AudioRing(sampleRate: 48000, capacity: 8)
        let input: [Float] = (0..<12).flatMap { [Float($0 + 1), -Float($0 + 1)] }
        input.withUnsafeBufferPointer {
            ring.write($0.baseAddress!, frames: 6, timeMs: 0)
            ring.write($0.baseAddress! + 12, frames: 6, timeMs: 1)
        }
        var out = [Float](repeating: 9, count: 6)
        ring.read(from: 3, frames: 3, into: &out)       // frame 3 has been overwritten
        XCTAssertEqual(out, [0, 0, 5, -5, 6, -6])
        ring.read(from: 11, frames: 3, into: &out)      // frames 12+ don't exist yet
        XCTAssertEqual(out, [12, -12, 0, 0, 0, 0])
        ring.read(from: -1, frames: 3, into: &out)
        XCTAssertEqual(out, [0, 0, 0, 0, 0, 0])
    }

    func testClockSmoothsJitterButFollowsJumps() {
        var clock = StreamClock(sampleRate: 48000)
        XCTAssertNil(clock.timeMs(ofFrame: 0))
        for i in 0..<500 {
            clock.observe(frame: i * 480, timeMs: 1000 + Double(i) * 10 + (i % 2 == 0 ? 2 : -2))
        }
        XCTAssertEqual(clock.timeMs(ofFrame: 48000)!, 2000, accuracy: 0.2)
        // One wild timestamp is ignored; a lasting change is followed.
        clock.observe(frame: 500 * 480, timeMs: 9000)
        XCTAssertEqual(clock.timeMs(ofFrame: 48000)!, 2000, accuracy: 0.2)
        for i in 500..<510 { clock.observe(frame: i * 480, timeMs: 4000 + Double(i) * 10) }
        XCTAssertEqual(clock.timeMs(ofFrame: 510 * 480)!, 9100, accuracy: 0.001)
    }

    func testClockNeverMovesFasterThanDevicesCanFollow() {
        var clock = StreamClock(sampleRate: 48000)
        for i in 0..<200 { clock.observe(frame: i * 480, timeMs: Double(i) * 10) }
        var previous = clock.timeMs(ofFrame: 0)!
        for i in 200..<3000 {   // the audio hardware hiccups and stays 15 ms late
            clock.observe(frame: i * 480, timeMs: Double(i) * 10 + 15)
            let now = clock.timeMs(ofFrame: 0)!
            XCTAssertLessThanOrEqual(abs(now - previous), 0.0101)   // 0.1% of 10 ms
            previous = now
        }
        XCTAssertEqual(previous, 15, accuracy: 0.1)
    }

    func testClockTracksDrift() {
        var clock = StreamClock(sampleRate: 48000)
        var t = 0.0
        for i in 0..<60_000 {   // 10 minutes of a device running 100 ppm slow
            t = Double(i) * 10 * 1.0001
            clock.observe(frame: i * 480, timeMs: t)
        }
        XCTAssertEqual(clock.timeMs(ofFrame: 59_999 * 480)!, t, accuracy: 0.1)
    }

    func testPacketLayout() {
        let samples: [Float] = [0, 1, -2, .nan]
        var b = samples.withUnsafeBufferPointer {
            AudioPacket(sampleRate: 44100, firstFrame: 1 << 33, playAtMs: 12.5).encode($0)
        }
        XCTAssertEqual(b.readInteger(endianness: .little, as: UInt32.self), 44100)
        XCTAssertEqual(b.readInteger(endianness: .little, as: UInt32.self), 2)
        XCTAssertEqual(b.readInteger(endianness: .little, as: UInt64.self).map(Double.init(bitPattern:)), Double(1 << 33))
        XCTAssertEqual(b.readInteger(endianness: .little, as: UInt64.self).map(Double.init(bitPattern:)), 12.5)
        let pcm = (0..<4).map { _ in b.readInteger(endianness: .little, as: Int16.self)! }
        XCTAssertEqual(pcm, [0, 32767, -32767, 0])
        XCTAssertEqual(b.readableBytes, 0)
    }

    func testPairingCode() {
        let code = PairingCode.random()
        XCTAssertEqual(code.count, 6)
        XCTAssertTrue(PairingCode.matches(code.lowercased(), code))
        XCTAssertFalse(PairingCode.matches("", code))
        XCTAssertFalse(PairingCode.matches(String(code.dropLast()), code))
    }
}
