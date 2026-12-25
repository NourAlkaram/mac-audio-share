#if os(macOS)
import AppKit
import AudioShareCore
import CoreAudio
import Observation

@MainActor @Observable
final class ShareModel {
    private(set) var isSharing = false
    /// Capture is being set up; the first time, this lasts until the permission prompt is answered.
    private(set) var isStarting = false
    private(set) var devices: [ConnectedDevice] = []
    private(set) var address: String?
    private(set) var code: String
    private(set) var problem: String?
    /// Set when sharing has run for a while without a single non-silent sample.
    private(set) var nothingHeard = false
    /// Minimum delay at which this Mac's current output can keep up.
    private(set) var minimumDelayForMac = 0

    var delayMs: Double {
        didSet {
            UserDefaults.standard.set(delayMs, forKey: "delayMs")
            applySettings()
        }
    }
    var playOnMac: Bool {
        didSet {
            UserDefaults.standard.set(playOnMac, forKey: "playOnMac")
            applySettings()
        }
    }
    var clicks = false { didSet { applySettings() } }

    private let server: StreamServer
    private let broadcaster: Broadcaster
    private let shared = SystemAudioCapture.Shared()
    /// Core Audio calls can block for as long as the permission prompt is up, so they stay off the main thread.
    private let audioQueue = DispatchQueue(label: "audioshare.capture", qos: .userInitiated)
    private var capture: SystemAudioCapture?
    private var ring: AudioRing?
    /// Identifies the latest start or stop, so that a slow, outdated start is ignored.
    private var generation = 0
    private var captureRate = 0.0
    private var captureDevice = AudioObjectID(kAudioObjectUnknown)
    private var port: Int?
    private var startedAt = Date.distantPast
    private var timer: Timer?

    init() {
        let defaults = UserDefaults.standard
        let code = defaults.string(forKey: "code") ?? PairingCode.random()
        defaults.set(code, forKey: "code")
        let delay = defaults.object(forKey: "delayMs") as? Double ?? 400
        self.code = code
        delayMs = delay
        playOnMac = defaults.object(forKey: "playOnMac") as? Bool ?? true
        server = StreamServer(code: code)
        broadcaster = Broadcaster(server: server, delayMs: delay)
        do { port = try server.start() } catch {
            problem = "Couldn’t open a network port: \(error.localizedDescription)"
        }
        applySettings()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        // For automated tests: open "Mac Audio Share.app" --args -startSharing YES -testClicks YES
        if defaults.bool(forKey: "startSharing") {
            clicks = defaults.bool(forKey: "testClicks")
            applySettings()
            start()
        }
    }

    var link: String? {
        guard let address, let port else { return nil }
        return "http://\(address):\(port)"
    }

    var linkWithCode: String? { link.map { "\($0)/#\(code)" } }

    func start() {
        problem = nil
        isSharing = true
        startCapture()
    }

    func stop() {
        generation += 1
        broadcaster.stop()
        if let old = capture { audioQueue.async { old.stop() } }
        capture = nil
        ring = nil
        isSharing = false
        isStarting = false
        nothingHeard = false
        clicks = false
    }

    private func fail(_ message: String) {
        stop()
        problem = message
        NSLog("Stopped sharing: %@", message)
    }

    func newCode() {
        code = PairingCode.random()
        UserDefaults.standard.set(code, forKey: "code")
        server.setCode(code)
    }

    private func startCapture() {
        generation += 1
        let current = generation
        broadcaster.stop()
        let old = capture
        let new = SystemAudioCapture(shared: shared)
        capture = new
        ring = nil
        isStarting = true
        captureDevice = (try? SystemAudioCapture.defaultOutputDevice()) ?? AudioObjectID(kAudioObjectUnknown)
        captureRate = Self.rate(of: captureDevice)
        audioQueue.async {
            old?.stop()
            let result = Result { try new.start() }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.captureStarted(result, generation: current) }
            }
        }
    }

    private func captureStarted(_ result: Result<AudioRing, Error>, generation current: Int) {
        guard current == generation else { return }
        isStarting = false
        switch result {
        case .success(let ring):
            self.ring = ring
            broadcaster.start(ring)
            startedAt = Date()
            NSLog("Capturing at %.0f Hz", ring.sampleRate)
        case .failure(let error):
            fail(error.localizedDescription)
        }
    }

    private func applySettings() {
        shared.delayMs.store(Int(delayMs), ordering: .relaxed)
        shared.playOnMac.store(playOnMac, ordering: .relaxed)
        shared.clicks.store(clicks, ordering: .relaxed)
        broadcaster.setDelay(delayMs)
    }

    private func refresh() {
        let current = server.devices
        if current != devices { devices = current }
        let newAddress = Network.localAddress()
        if newAddress != address { address = newAddress }
        guard isSharing, !isStarting, let ring else { return }

        // Follow the user when they plug in headphones or switch output.
        if let device = try? SystemAudioCapture.defaultOutputDevice(),
           device != captureDevice || Self.rate(of: device) != captureRate {
            return startCapture()
        }
        if ring.written == 0, Date().timeIntervalSince(startedAt) > 5 {
            NSLog("Input layout: %d", shared.inputLayout.load(ordering: .relaxed))
            return fail("macOS isn’t delivering any sound to this app. Try starting again, or choose another sound output.")
        }
        let silent = !shared.heardSound.load(ordering: .relaxed) && Date().timeIntervalSince(startedAt) > 8
        if silent != nothingHeard { nothingHeard = silent }
        // 30 ms covers the hardware buffers on top of the latency the device reports.
        let minimum = shared.outputLatencyMs.load(ordering: .relaxed) + 30
        if minimum != minimumDelayForMac { minimumDelayForMac = minimum }
    }

    private static func rate(of device: AudioObjectID) -> Double {
        var address = SystemAudioCapture.address(kAudioDevicePropertyNominalSampleRate)
        var rate = 0.0
        var size = UInt32(MemoryLayout<Double>.size)
        AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate)
        return rate
    }
}

enum Network {
    /// This Mac's IPv4 address on the local network, preferring built-in interfaces over VPNs.
    static func localAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var found: [(name: String, address: String)] = []
        for entry in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let i = entry?.pointee, let sa = i.ifa_addr, sa.pointee.sa_family == sa_family_t(AF_INET),
                  i.ifa_flags & UInt32(IFF_UP) != 0, i.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let address = String(cString: host)
            if !address.hasPrefix("169.254.") { found.append((String(cString: i.ifa_name), address)) }
        }
        let lan = found.filter { $0.name.hasPrefix("en") }.sorted { $0.name < $1.name }
        return (lan.first ?? found.first)?.address
    }
}
#endif
