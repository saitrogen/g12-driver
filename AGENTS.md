# G12 pen tablet driver

Goal: a native arm64 macOS menu bar app that replaces `/Applications/TabletDriver.app` (Intel-only, stops with macOS 28). Personal use on this Mac. The user mainly writes with the pen.

- Read `docs/protocol.md` before any work on USB input, pressure, buttons or mapping.
- `research/` holds decompiled code of the old driver, as evidence only. Write new code from `docs/protocol.md`.
- Run one driver at a time: quit the old app before a test. Keep it installed until the new one passes every feature test on the real tablet.
- `Sources/G12Core` is pure logic, tested with recordings from the real tablet. `Sources/G12Driver` is the menu bar app. Put new pen behavior in the core with a test.
- `swift test` runs the tests. `./build.sh` builds the app. `tools/record.sh` makes new recordings (the user must do the pen steps); `tools/analyze.py` reads them.
- The installed app is `/Applications/G12 Driver.app`. After `./build.sh`, quit it and move the new build there. The user must then allow Accessibility and Input Monitoring again.
