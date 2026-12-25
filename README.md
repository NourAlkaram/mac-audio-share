<div align="center">

<img src="Support/icon.png" width="112" alt="">

# Mac Audio Share

**Play your Mac's sound on every phone, tablet, computer and TV in the house, in sync.**<br>
The devices only need a web browser.

[![Build](https://github.com/Saharshv/mac-audio-share/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/Saharshv/mac-audio-share/actions/workflows/build.yml)
[![Release](https://img.shields.io/github/v/release/Saharshv/mac-audio-share)](https://github.com/Saharshv/mac-audio-share/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[**Download for macOS 14.2+**](https://github.com/Saharshv/mac-audio-share/releases/latest/download/Mac-Audio-Share.zip)

<img src="docs/hero.png" width="860" alt="The Mac app showing a QR code and three connected devices marked In sync, next to two phones showing Playing in sync"><br>
<sub>The real app, with emulated devices listening.</sub>

</div>

- **Everything the Mac plays**, from any app, with no audio driver to install.
- **As many devices as you like.** Scan a QR code and tap one button.
- **In sync, including the Mac.** Each device follows the Mac's clock and allows for its own output delay.
- **Private to your network.** No account and no cloud, and devices need a code to join.

## Get started

1. [Download the app](https://github.com/Saharshv/mac-audio-share/releases/latest/download/Mac-Audio-Share.zip), unzip it and open it.
   It isn't notarized by Apple yet, so macOS blocks it the first time: go to
   **System Settings › Privacy & Security** and click **Open Anyway**.
2. Click **Start Sharing** and allow the app to record system audio.
3. On each device, scan the QR code, or open the address shown and type the code. Tap **Listen on this device**.

## If something is off

| Problem | What to do |
| --- | --- |
| A device sounds late or early | Bluetooth speakers and TVs often add a delay without reporting it. Turn on **Play test clicks** on the Mac, then tap **Play earlier** or **Play later** on the device until the clicks line up. It remembers the setting. |
| Sound drops out | Raise the delay in the Mac app. |
| Video runs ahead of the sound | Everything plays about 0.4 s late so that devices can line up. Lower the delay to reduce this. |
| A device can't connect | Check that it is on the same network and that the macOS firewall allows the app. Guest networks often keep devices apart. |

Tell us how your devices do with a [device report](https://github.com/Saharshv/mac-audio-share/issues/new?template=device.yml).
It is the most useful thing you can contribute right now: so far, sync has been measured between desktop browsers in
automated tests, not across a wide range of real phones and TVs.

## Limits

- A device needs a web browser, so AirPlay, Chromecast and Sonos speakers without one can't join.
- The page must stay open. Phones may pause it when locked or when you switch apps.
- Sound travels unencrypted over your network. See [SECURITY.md](SECURITY.md).
- Some apps' protected audio may be captured as silence.
- A Multi-Output Device can't be the Mac's sound output while sharing.

**Other tools that may suit you better:** [Airfoil](https://www.rogueamoeba.com/airfoil/mac/) (paid) sends Mac audio to
AirPlay speakers. [Snapcast](https://github.com/snapcast/snapcast) is a mature choice for a permanent multi-room setup.

## How it works

```mermaid
flowchart LR
    apps[Apps on the Mac] --> tap[Core Audio process tap]
    tap --> stamp["20 ms packets, each stamped<br>with when to be heard"]
    stamp -- WebSocket --> a[Phone browser]
    stamp -- WebSocket --> b[TV browser]
    tap -- same delay --> mac[Mac speakers]
```

The Mac silences the original sound and plays it back after a short delay, along with everyone else. Each browser keeps
measuring its offset from the Mac's clock and its own output latency, schedules each packet for the right moment, and
resamples by up to 0.2% to follow clock drift. In automated tests, every click came out within 1 ms of its target
in three browsers running on one machine, one of them on a simulated bad connection.

## Build it yourself

    git clone https://github.com/Saharshv/mac-audio-share.git
    cd mac-audio-share
    scripts/build-app.sh

This creates `build/Mac Audio Share.app`. It needs Xcode 16 or its command line tools. macOS may ask for the audio
permission again after each build; set `SIGN_IDENTITY` to a signing certificate to avoid that.

## Contributing

Bug reports, device reports and code are all welcome. [CONTRIBUTING.md](CONTRIBUTING.md) explains how to build and test,
including without a Mac. [@Saharshv](https://github.com/Saharshv) approves every pull request.

[MIT licensed](LICENSE).
