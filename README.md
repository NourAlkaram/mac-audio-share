# Mac Audio Share

Plays your Mac's sound on many devices at once, in sync, over Wi-Fi. Phones, tablets, computers and
TVs only need a web browser. There is nothing to install on them.

## Use it

1. Open **Mac Audio Share** and click **Start Sharing**. macOS asks for permission to record system audio the first time.
2. On each device, scan the QR code, or open the address shown and type the code.
3. Tap **Listen on this device**. Repeat for as many devices as you like.

Requires macOS 14.2 or later.

**Sound and video:** all devices, including the Mac, play about 0.4 s behind the original so that they can play
together. Video on the Mac will therefore run ahead of the sound. Lowering the delay reduces this.

**A device sounds late or early:** the app corrects for the delay each browser reports, but Bluetooth speakers and
TVs often add more without saying so. Turn on **Play test clicks** on the Mac, then use **Play earlier** /
**Play later** on that device until the clicks line up. The device remembers the setting.

**Sound drops out:** raise the delay.

**A device can't connect:** check that it is on the same network, and that the macOS firewall allows incoming
connections for the app. Guest networks often block devices from reaching each other.

## Limits

- A device needs a web browser. AirPlay, Chromecast and Sonos speakers without one can't join.
- The page must stay open. Phones may pause it when locked or when you switch apps.
- The sound is sent unencrypted. The code keeps others on the network from connecting, but not from intercepting traffic.
- Some apps' protected audio may be captured as silence.
- A Multi-Output Device can't be used as the Mac's sound output while sharing.

## Build it

    scripts/build-app.sh          # creates build/Mac Audio Share.app

Needs Xcode 16 or its command line tools. Every push also builds the app; it is attached to the run under
**Actions**. It isn't notarized, so the first time you open a downloaded copy, macOS blocks it: go to
System Settings › Privacy & Security and click **Open Anyway**. macOS may ask for the audio permission again
after each new build. Set `SIGN_IDENTITY` to a signing certificate to avoid that.

## How it works

- `SystemAudioCapture` uses a Core Audio process tap to capture and silence everything the Mac plays, then plays it
  back on the Mac after the shared delay.
- `Broadcaster` cuts it into 20 ms packets, each stamped with the time on the Mac's clock at which it must be heard.
- `receiver.js` measures the offset to the Mac's clock and the device's output latency, schedules packets
  accordingly, and resamples by up to 0.2% to follow clock drift.

Tests: `swift test`, and `node Tests/e2e/sync.test.js .build/debug/audioshare-dev`, which measures when clicks
come out of several browsers, one of them on a simulated bad connection.
