#!/bin/zsh
# Builds build/G12 Driver.app. With the certificate from tools/make-certificate.sh, macOS keeps the permissions after an update.
set -euo pipefail
cd "${0:A:h}"
swift build -c release --product G12Driver
app="build/G12 Driver.app"
bin=$(swift build -c release --show-bin-path)/G12Driver
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/G12Driver"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
rm -rf "$app/Contents/Resources/Voice"; cp -R Resources/Voice "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.g12driver</string>
<key>CFBundleName</key><string>G12 Driver</string>
<key>CFBundleExecutable</key><string>G12Driver</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>2.6</string>
<key>CFBundleVersion</key><string>12</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
who="G12 Driver Signing"
if ! security find-identity -p codesigning | grep -q "\"$who\""; then
  echo "No certificate: macOS will ask for the permissions again. Run tools/make-certificate.sh first to stop that."; who=-
fi
codesign --force --options runtime --sign "$who" "$app"
codesign --verify --strict "$app"
file "$app/Contents/MacOS/G12Driver"
