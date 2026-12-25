# Contributing

Thanks for helping. Reports of how the app behaves on real devices are as useful as code.

## Reporting

- **Something is broken or out of sync:** open a [bug report](https://github.com/Saharshv/mac-audio-share/issues/new/choose).
- **A security problem:** report it privately, as described in [SECURITY.md](SECURITY.md).

## Changing code

1. For anything larger than a fix, open an issue first so we can agree on the approach.
2. Fork the repository and make your change on a branch.
3. Run the tests that apply, and add one if you fixed a bug.
4. Open a pull request. @Saharshv reviews and approves every one before it is merged.

### Building

`scripts/build-app.sh` creates `build/Mac Audio Share.app`. You need macOS 14.2 and Xcode 16, or its command line tools.

You don't need a Mac to work on the receiver page, the server or the sync logic. Those also build on Linux:

    swift run audioshare-dev        # streams a click track; open http://localhost:8730/#TEST22

### Testing

| Command | What it checks | Runs on |
| --- | --- | --- |
| `swift test` | Buffering, timeline and packet format | macOS, Linux |
| `node Tests/e2e/sync.test.js .build/debug/audioshare-dev` | When clicks come out of several browsers | macOS, Linux |
| `Tests/e2e/app-smoke.sh` | The real app capturing real sound | CI only |

The sync test needs `npm install --no-save playwright && npx playwright install chromium` and `swift build` first.

### Where things are

| Path | What it is |
| --- | --- |
| `Sources/MacAudioShare` | The Mac app: capture, playback on the Mac, and the window |
| `Sources/AudioShareCore` | Timeline, packets and the server |
| `Sources/AudioShareCore/Web` | The page that devices open |

Two rules keep the sound clean: code in `Renderer.process` runs on the real-time audio thread, so it must not lock,
allocate or do I/O; and the receiver must keep working over plain `http`, where browsers disable features such as AudioWorklet.
