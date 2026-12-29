#!/bin/bash
# Builds one download into out/. usage: tools/release.sh mac|windows|linux
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(sed -n 's/^version = "\(.*\)"/\1/p' player/Cargo.toml | head -1)
mkdir -p out
build() { (cd player && cargo build --profile dist --locked "$@"); }
case "$1" in
  mac)
    rustup target add aarch64-apple-darwin x86_64-apple-darwin
    build --target aarch64-apple-darwin
    build --target x86_64-apple-darwin
    app=out/amoled-live.app
    mkdir -p "$app/Contents/MacOS"
    lipo -create -output "$app/Contents/MacOS/amoled" player/target/{aarch64,x86_64}-apple-darwin/dist/amoled
    cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>amoled-live</string>
<key>CFBundleIdentifier</key><string>com.egebulut.amoledlive</string>
<key>CFBundleExecutable</key><string>amoled</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
    codesign --force --sign - "$app"
    (cd out && ditto -c -k --keepParent amoled-live.app "amoled-live-$version-mac.zip" && rm -r amoled-live.app)
    ;;
  windows)
    build
    cp player/target/dist/amoled.exe "out/amoled-live-$version-windows.exe"
    ;;
  linux)
    tools/ci-setup.sh packages
    build
    tar -C player/target/dist -czf "out/amoled-live-$version-linux.tar.gz" amoled
    ;;
esac
