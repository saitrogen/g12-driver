# G12 Driver

A native Apple Silicon menu bar driver for the PING-IT G12 pen tablet (USB `08F2:6811`). It replaces the maker's Intel-only driver.

Cursor, click, pressure, line smoothing, 2 pen buttons, 12 tablet buttons, button presets for each group of apps (writing, browsing, coding, drawing), button names on the screen, a picture of all buttons when you point at the menu bar icon, a second action when you hold a button, straight lines, fine writing, drawing on top of any app with a wheel menu and clean shapes, tablet health and calibration, restart after a crash, hold to scroll, rotation, tablet area and screen choice.

## Build and install

Needs Xcode and macOS 14 or later.

```sh
tools/make-certificate.sh   # once: updates then keep their permissions
swift test
./build.sh
mv "build/G12 Driver.app" /Applications/
```

Open the app, then allow Accessibility and Input Monitoring. Quit the maker's driver first; the new one pauses while it runs.

## Layout

- `Sources/G12Core`: pen logic, tested with real recordings
- `Sources/G12Driver`: menu bar app
- `docs/protocol.md`: tablet data format
- `docs/behavior.md`, `docs/ink.md`: required behavior, the source for the independent tests
- `tools/`: recorder, analyzer, signing certificate and icon
- `research/`: decompiled code of the maker's driver. Local only, not in git.
