#!/bin/bash
# Builds the downloads for one system into out/: an installer and a portable zip.
# usage: tools/release.sh mac|windows|linux|android
# android signs with AMOLED_ANDROID_KEYSTORE (a file) and AMOLED_ANDROID_PASSWORD.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(sed -n 's/^version = "\(.*\)"/\1/p' player/Cargo.toml | head -1)
name="amoled-live-$version"
mkdir -p out && rm -f "out/$name-$1"*
if [ "$1" != android ]; then
  rm -rf stage && mkdir stage
  trap 'rm -rf stage' EXIT
fi
build() { (cd player && cargo build --profile dist --locked "$@"); }
# A folder named data next to the program makes it portable: see config::dir.
portable() {
  mkdir -p stage/amoled-live/data
  echo "Settings and wallpapers of this portable copy live here." > stage/amoled-live/data/README.txt
  cp LICENSE stage/amoled-live/
}
case "$1" in
  mac)
    rustup target add aarch64-apple-darwin x86_64-apple-darwin
    build --target aarch64-apple-darwin --target x86_64-apple-darwin
    lipo -create -output stage/amoled player/target/{aarch64,x86_64}-apple-darwin/dist/amoled
    tools/smoke.sh stage/amoled
    mkdir stage/disk
    tools/mac-app.sh stage/amoled stage/disk/amoled-live.app
    ditto -c -k --keepParent stage/disk/amoled-live.app "out/$name-mac-portable.zip"
    ln -s /Applications stage/disk/Applications
    hdiutil create -quiet -volname amoled-live -srcfolder stage/disk -format ULFO "out/$name-mac.dmg"
    ;;
  windows)
    build
    portable
    cp player/target/dist/amoled.exe stage/amoled-live/amoled.exe
    # The same program marked as a window program (PE subsystem 3 to 2), so that no
    # console opens with it. amoled.exe stays for the command line.
    python - <<'PY'
data = bytearray(open("stage/amoled-live/amoled.exe", "rb").read())
at = int.from_bytes(data[0x3C:0x40], "little") + 0x5C
assert data[at] == 3, "not a console program"
data[at] = 2
open("stage/amoled-live/amoled-live.exe", "wb").write(data)
PY
    tools/smoke.sh stage/amoled-live/amoled-live.exe
    (cd stage && 7z a -bso0 "../out/$name-windows-portable.zip" amoled-live)
    iscc="/c/Program Files (x86)/Inno Setup 6/ISCC.exe"
    [ -e "$iscc" ] || choco install innosetup -y --no-progress
    MSYS2_ARG_CONV_EXCL='*' "$iscc" /Qp "/DVersion=$version" tools/windows.iss
    ;;
  linux)
    tools/ci-setup.sh packages
    sudo apt-get install -qy xvfb dbus-x11
    build
    xvfb-run -a dbus-run-session tools/smoke.sh player/target/dist/amoled
    portable
    cp player/target/dist/amoled stage/amoled-live/
    (cd stage && zip -qr "../out/$name-linux-portable.zip" amoled-live)
    deb=stage/deb
    install -Dm755 player/target/dist/amoled $deb/usr/bin/amoled
    install -Dm644 tools/icon.png $deb/usr/share/icons/hicolor/512x512/apps/amoled-live.png
    install -Dm644 LICENSE $deb/usr/share/doc/amoled-live/copyright
    mkdir -p $deb/usr/share/applications $deb/DEBIAN
    cat > $deb/usr/share/applications/amoled-live.desktop <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=amoled-live
Comment=Live wallpapers that keep your pixels off
Comment[tr]=Piksellerini kapalı tutan canlı duvar kağıtları
Exec=amoled
Icon=amoled-live
Categories=Utility;
DESKTOP
    cat > $deb/DEBIAN/control <<CONTROL
Package: amoled-live
Version: $version
Architecture: $(dpkg --print-architecture)
Maintainer: Ege BULUT <egebulut.iletisim@outlook.com>
Depends: libwebkit2gtk-4.1-0, libssl3 | libssl3t64, libxkbcommon-x11-0, libvulkan1, mesa-vulkan-drivers | nvidia-driver
Section: utils
Priority: optional
Homepage: https://github.com/Ege-BULUT/amoled-live
Description: Live wallpapers that keep your pixels off
 Wallpapers are small GPU shaders, drawn by one light player.
CONTROL
    dpkg-deb --build --root-owner-group $deb "out/$name-linux.deb"
    sudo apt-get install -qy "./out/$name-linux.deb" # proves that the package installs
    amoled --version
    ;;
  android)
    : "${AMOLED_ANDROID_KEYSTORE:?no signing key: phones refuse an app without one}"
    # With a signed gallery at hand, the app carries it and works before its first connection.
    bundle=
    if [ ! -e dist/index.sig ]; then echo "no signed dist/: this app reads the gallery from the internet only" >&2
    elif [ -n "$(find wallpapers -newer dist/index.json)" ]; then echo "dist/ is older than wallpapers/: run amoled index and tools/sign.js again" >&2; exit 1
    else bundle=-Pbundle=../dist; fi
    (cd android && ./gradlew --console=plain -q testDebugUnitTest assembleRelease $bundle)
    cp android/app/build/outputs/apk/release/app-release.apk "out/$name-android.apk"
    ;;
  *) echo "usage: tools/release.sh mac|windows|linux|android"; exit 1 ;;
esac
ls -l out
