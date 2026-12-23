# G12 Driver

A native Apple Silicon menu bar driver for the PING-IT G12 pen tablet (USB `08F2:6811`). It replaces the maker's Intel-only driver.

Cursor, click, pressure, 2 pen buttons, 12 tablet buttons, rotation, tablet area and screen choice.

## Build and install

Needs Xcode and macOS 14 or later.

```sh
swift test
./build.sh
mv "build/G12 Driver.app" /Applications/
```

Open the app, then allow Accessibility and Input Monitoring. Quit the maker's driver first; the new one pauses while it runs.

## Layout

- `Sources/G12Core`: pen logic, tested with real recordings
- `Sources/G12Driver`: menu bar app
- `docs/protocol.md`: tablet data format
- `tools/`: recorder and analyzer
- `research/`: decompiled code of the maker's driver. Local only, not in git.
