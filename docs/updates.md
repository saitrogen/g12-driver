# Updates: required behavior

1. The app looks for an update only when the person asks: menu bar or Settings, General, "Check for Updates…". It sends nothing about the person or the Mac.
2. It reads the newest release of `saitrogen/g12-driver` on GitHub. A release counts only if its number is higher than the running version (2.10 is higher than 2.9; 2.5 and 2.5.0 are the same) and it has a `.zip` file.
3. It shows the new number and the release notes. "Update and Restart" does the rest: download, check, replace, restart. "Later" changes nothing.
4. The download must be signed with the same certificate as the running app, be unchanged, and have the number of the release. Else it is refused and the old app stays.
5. The new app takes the place of the old one in one step. No old copy and no download stay on the disk, also after an error.
6. Settings and macOS permissions stay.
7. Only one update runs at a time. Each error gives a message that says what to do.

Release a version: `tools/release.sh <version> <file with notes>`.
Test the whole way: install an older build, quit it, then `open "/Applications/G12 Driver.app" --args --update` updates without a question.
