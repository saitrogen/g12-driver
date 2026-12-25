# G12 Driver

A native Apple Silicon menu bar driver for the PING-IT G12 pen tablet (USB `08F2:6811`). It replaces the maker's Intel-only driver.

Cursor, click, pressure, line smoothing, 2 pen buttons, 12 tablet buttons, button presets for each group of apps (writing, browsing, coding, drawing), button names on the screen, a picture of all buttons when you point at the menu bar icon, a second action when you hold a button, straight lines, fine writing, drawing on top of any app with a wheel menu (you choose what is in it, its size, speed and button) and clean shapes, tablet health and calibration, a tutorial with short films, restart after a crash, hold to scroll, rotation, tablet area and screen choice.

## Install

You need macOS 14 or later and a Mac with Apple Silicon.

1. Download the `.zip` from the [newest release](https://github.com/saitrogen/g12-driver/releases/latest), open it, and move **G12 Driver** to the Applications folder.
2. Open it. Apple did not check this app, so macOS stops it the first time. Go to System Settings, Privacy & Security, and click **Open Anyway**.
3. Allow **Accessibility** (moves the cursor) and **Input Monitoring** (reads the tablet).
4. Quit the maker's driver, if you have it. The new one pauses while it runs.

A short tutorial opens at the first start: a film with a voice for each feature, and a page beside it to practice with your pen. The speaker button turns the voice off. The voice is synthetic: Easton, made with [Phonon 31M](https://huggingface.co/gradium/phonon-31m-en) (Apache 2.0).

**Updates:** click the pen icon in the menu bar, then **Check for Updates…**. The app downloads the new version, replaces itself and starts again. It connects to the internet only when you click this.

This works with one tablet model, the G12 (USB `08F2:6811`). The project has no connection with PING-IT.

## Build it yourself

Needs Xcode.

```sh
tools/make-certificate.sh   # once: updates then keep their permissions
swift test
./build.sh
mv "build/G12 Driver.app" /Applications/
```

An app that you build has your own certificate, so it cannot update itself from the releases here.

## Layout

- `Sources/G12Core`: pen logic, tested with real recordings
- `Sources/G12Driver`: menu bar app
- `docs/tutorial.md`, `docs/practice.md`: how the tutorial and its practice page work
- `docs/protocol.md`: tablet data format
- `docs/behavior.md`, `docs/ink.md`: required behavior, the source for the independent tests
- `tools/`: recorder, analyzer, signing certificate and icon
- `docs/updates.md`: how updates work

## License

[MIT](LICENSE)
