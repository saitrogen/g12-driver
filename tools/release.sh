#!/bin/zsh
# Publishes a version: tools/release.sh <version> <file with notes>
# Tests, builds, checks the signature, pushes main with a tag, and puts the zip on GitHub. The apps find it from there.
set -euo pipefail
cd "${0:A:h}/.."
version=${1:?version, for example 2.6} notes=${2:?file with the notes}
# Every installed copy accepts only this certificate.
leaf=a567a05c65554682e59d5ef5b77cab19fdc6bccb
stop() { print -u2 "Stopped: $1"; exit 1 }
[[ $version == <->.<->(|.<->) ]] || stop "the version must be numbers, such as 2.6"
[[ -s $notes ]] || stop "the notes are empty"
[[ $(git branch --show-current) == main ]] || stop "not on main"
[[ -z $(git status --porcelain) ]] || stop "commit your changes first"
git fetch -q origin main --tags
git merge-base --is-ancestor origin/main HEAD || stop "GitHub has commits that are not here"
[[ -z $(git tag -l "v$version") ]] || stop "v$version is already there"
swift build --build-tests 2>&1 | grep -E "error:" && stop "the tests do not build"
swift test --skip-build --parallel --num-workers 6 >/tmp/g12-release-tests.txt 2>&1 || stop "a test failed, see /tmp/g12-release-tests.txt"
now=$(sed -n '/CFBundleVersion/s/.*<string>\([0-9]*\)<.*/\1/p' build.sh)
sed -i '' -E "/CFBundleShortVersionString/s|<string>[^<]*<|<string>$version<|; /CFBundleVersion/s|<string>[^<]*<|<string>$((now + 1))<|" build.sh
trap 'git checkout -q -- build.sh' EXIT
./build.sh
codesign --verify --strict -R="identifier \"local.g12driver\" and certificate leaf = H\"$leaf\"" "build/G12 Driver.app" || stop "wrong certificate"
zip="build/G12-Driver-$version.zip"
ditto -c -k --norsrc --keepParent "build/G12 Driver.app" "$zip"
git commit -qm "Release $version" build.sh
trap - EXIT
git tag "v$version"
git push -q origin main "v$version"
gh release create "v$version" "$zip" --verify-tag --title "G12 Driver $version" --notes-file "$notes"
