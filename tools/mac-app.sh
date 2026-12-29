#!/bin/bash
# Wraps a built binary as a Mac app, so that Spotlight and the Dock know it.
# usage: tools/mac-app.sh player/target/release/amoled /Applications/amoled-live.app
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
version=$(sed -n 's/^version = "\(.*\)"/\1/p' "$here/../player/Cargo.toml" | head -1)
# bundle <folder> <identifier> <extra plist lines>
bundle() {
  mkdir -p "$1/Contents/MacOS" "$1/Contents/Resources"
  # A new file, not an overwrite: a running copy keeps the old one.
  cp "$program" "$1/Contents/MacOS/amoled.new"
  mv "$1/Contents/MacOS/amoled.new" "$1/Contents/MacOS/amoled"
  cp "$here/icon.icns" "$1/Contents/Resources/icon.icns"
  cat > "$1/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>amoled-live</string>
<key>CFBundleIdentifier</key><string>$2</string>
<key>CFBundleExecutable</key><string>amoled</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>tr</string></array>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
$3</dict></plist>
PLIST
  codesign --force --sign - "$1"
}
program=$1
# The desktop player is a second app inside the first, without a Dock icon.
bundle "$2/Contents/Helpers/amoled-player.app" com.egebulut.amoledlive.player "<key>LSUIElement</key><true/>
"
# The screen saver, which macOS also plays behind the lock screen. Its host needs arm64e.
saver="$2/Contents/Resources/amoled-live.saver"
rm -rf "$saver" && mkdir -p "$saver/Contents/MacOS" "$saver/Contents/Resources"
clang -fobjc-arc -Wall -Werror -Os -bundle -arch arm64e -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 \
  -framework ScreenSaver -framework WebKit -framework AppKit "$here/../player/saver/Saver.m" -o "$saver/Contents/MacOS/amoled-saver"
cp "$here/../player/saver/saver.html" "$here/../site/engine.js" "$here/../site/font.png" "$saver/Contents/Resources/"
cat > "$saver/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>amoled-live</string>
<key>CFBundleIdentifier</key><string>com.egebulut.amoledlive.saver</string>
<key>CFBundleExecutable</key><string>amoled-saver</string>
<key>CFBundlePackageType</key><string>BNDL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>NSPrincipalClass</key><string>AmoledSaver</string>
</dict></plist>
PLIST
codesign --force --sign - "$saver"
bundle "$2" com.egebulut.amoledlive ""
