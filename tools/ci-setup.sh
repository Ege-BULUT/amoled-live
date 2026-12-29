#!/bin/sh
# Prepares a Linux runner: a software Vulkan driver to render with, the webview
# headers, and the amoled binary unless the cache already had it.
set -e
cd "$(dirname "$0")/.."
sudo apt-get update -q
sudo apt-get install -qy mesa-vulkan-drivers libvulkan1 libxkbcommon-x11-0 libwebkit2gtk-4.1-dev libgtk-3-dev libssl-dev
[ "$1" = packages ] && exit 0
[ -x player/target/release/amoled ] || (cd player && cargo build --release --locked)
