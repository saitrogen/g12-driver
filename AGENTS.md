# G12 pen tablet driver

Goal: a native arm64 macOS menu bar app that replaces `/Applications/TabletDriver.app` (Intel-only, stops with macOS 28). Open source: https://github.com/saitrogen/g12-driver. The user mainly writes with the pen.

- Read `docs/protocol.md` before any work on USB input, pressure, buttons or mapping.
- `research/` holds decompiled code of the old driver, as evidence only. Write new code from `docs/protocol.md`.
- Run one driver at a time: quit the old app before a test. Keep it installed until the new one passes every feature test on the real tablet.
- `Sources/G12Core` is pure logic, tested with recordings from the real tablet. `Sources/G12Driver` is the menu bar app. Put new pen behavior in the core with a test.
- `swift test` runs the tests. `./build.sh` builds the app. `tools/record.sh` makes new recordings (the user must do the pen steps); `tools/analyze.py` reads them.
- The installed app is `/Applications/G12 Driver.app`. After `./build.sh`, quit it and move the new build there. For users, the app updates itself. `tools/make-certificate.sh` made the signing certificate in the login keychain; without it, each update loses the Accessibility and Input Monitoring permissions.
- New core behavior: write its rules and interface in `docs/behavior.md`, `docs/ink.md` or `docs/practice.md` first. A separate tester agent then writes `Tests/G12BehaviorTests`, `Tests/G12InkTests` or `Tests/G12PracticeTests` from those files only, without reading `Sources/`. Fix the code, not these tests.
- Button presets are in `Sources/G12Core/Presets.swift`. Check each shortcut against the app's own source or menu before you add it (OpenBoard redo is ⌘Y).
- The app log is `~/Library/Logs/G12 Driver.log`. It gets one line of tablet measurements for each minute of pen use.
- A second `G12Driver --guard` process is normal: it starts the app again after a crash. Quit the app with AppleScript or `kill -TERM`; `kill -9` counts as a crash.
- The CPU must stay at zero while the pen is away: use notifications and `Engine.needsTick`, not a timer that always runs. `SMAppService.status` takes 15 ms.
- To release: `tools/release.sh <version> <notes file>` on a committed `main`. It tests, builds, pushes and publishes. The app updates itself from there (`docs/updates.md`). Everything in this repo is public: no private data in commits, recordings or notes.
- The signing certificate is the only key to updates: an app signed with another one is refused by every installed copy.
- The tutorial shows the real behavior (`docs/tutorial.md`). When a feature changes, change its lesson in `Lessons.swift` and look at it with `tools/films.sh 10 <lesson number>`. After a change of a caption, run `tools/voice.sh` first. Voice models must allow commercial use, because the app is MIT.
- Overlays use `ScreenPanels`, one panel on each screen.
