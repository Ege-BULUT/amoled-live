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
    lipo -create -output out/amoled player/target/{aarch64,x86_64}-apple-darwin/dist/amoled
    tools/mac-app.sh out/amoled out/amoled-live.app
    rm out/amoled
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
