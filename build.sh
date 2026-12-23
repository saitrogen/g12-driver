#!/bin/zsh
# Builds build/G12 Driver.app. macOS asks for Accessibility permission again after a rebuild (no signing certificate).
set -e
cd "${0:A:h}"
swift build -c release --product G12Driver 2>&1 | grep -E 'error|warning|Compiling|complete' || true
app="build/G12 Driver.app"
bin=$(swift build -c release --show-bin-path)/G12Driver
[[ -x $bin ]]
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/G12Driver"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.g12driver</string>
<key>CFBundleName</key><string>G12 Driver</string>
<key>CFBundleExecutable</key><string>G12Driver</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --options runtime --sign - "$app"
file "$app/Contents/MacOS/G12Driver"
