#if os(macOS)
import AppKit
import AudioShareCore
import CoreImage.CIFilterBuiltins
import SwiftUI

struct MacAudioShareApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = ShareModel()

    var body: some Scene {
        Window("Mac Audio Share", id: "main") {
            ContentView(model: model)
        }
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    // Closing the window shouldn't cut the music; quitting does.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

struct ContentView: View {
    @Bindable var model: ShareModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            connect
            Button(model.isSharing ? "Stop Sharing" : "Start Sharing") {
                model.isSharing ? model.stop() : model.start()
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .tint(model.isSharing ? .red : .accentColor)
            .frame(maxWidth: .infinity)
            messages
            Divider()
            deviceList
            Divider()
            settings
        }
        .padding(20)
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var connect: some View {
        HStack(spacing: 16) {
            if let link = model.link, let full = model.linkWithCode {
                if let qr = QRCode.image(full) {
                    Image(nsImage: qr).interpolation(.none).resizable().frame(width: 130, height: 130)
                        .accessibilityLabel("QR code for \(link)")
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Scan with a phone, or open this address on any device on the same Wi-Fi:")
                        .fixedSize(horizontal: false, vertical: true)
                    Text(link).bold().textSelection(.enabled)
                    HStack {
                        Text("Code: ") + Text(model.code).font(.body.monospaced()).bold()
                        Button("New Code") { model.newCode() }
                            .controlSize(.small)
                            .help("Disconnects every device that used the old code")
                    }
                }
            } else {
                Label("Connect this Mac to a network to share audio.", systemImage: "wifi.slash")
            }
        }
    }

    @ViewBuilder private var messages: some View {
        if let problem = model.problem {
            Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
        }
        if model.isStarting {
            Text("Starting. If macOS asks, allow this app to record system audio.").foregroundStyle(.secondary)
        }
        if model.nothingHeard && !model.clicks {
            VStack(alignment: .leading, spacing: 6) {
                Text("No sound captured yet. If something is playing, allow this app under System Audio Recording Only, then start sharing again.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Privacy Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                }
                .controlSize(.small)
            }
            .foregroundStyle(.secondary)
        }
        if model.isSharing && model.playOnMac && Double(model.minimumDelayForMac) > model.delayMs {
            Text("This Mac’s sound output needs a delay of at least \(model.minimumDelayForMac) ms to stay in sync.")
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var deviceList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Devices").font(.headline)
            if model.devices.isEmpty {
                Text("No devices connected.").foregroundStyle(.secondary)
            }
            ForEach(model.devices) { device in
                HStack {
                    VStack(alignment: .leading) {
                        Text(device.name)
                        Text(device.address).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(status(device)).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
    }

    private func status(_ device: ConnectedDevice) -> String {
        guard device.state == "playing", let error = device.syncErrorMs else { return "Waiting" }
        return abs(error) < 5 ? "In sync" : "Adjusting (\(Int(error)) ms)"
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Also play on this Mac, in sync", isOn: $model.playOnMac)
            Toggle("Play test clicks instead of system audio", isOn: $model.clicks).disabled(!model.isSharing)
            VStack(alignment: .leading, spacing: 2) {
                Slider(value: $model.delayMs, in: 150...2000, step: 50) { Text("Delay") }
                Text("\(Int(model.delayMs)) ms. Raise it if sound drops out; lower it to keep video closer to the sound.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

enum QRCode {
    static func image(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage,
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        // White margin, so that it also scans in dark mode.
        let size = output.extent.width + 4
        return NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSGraphicsContext.current?.imageInterpolation = .none
            NSImage(cgImage: cg, size: output.extent.size).draw(in: rect.insetBy(dx: 2, dy: 2))
            return true
        }
    }
}
#endif
