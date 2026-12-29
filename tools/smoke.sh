#!/bin/bash
# Opens the real app window and the real desktop player for a few seconds, in a
# throwaway home. Catches what unit tests cannot: crashes in windows and webviews.
# Uses the signed dist/ (amoled index) if there is one, or else the public gallery.
# Without either, it skips the download and shows the folders in wallpapers/. usage: tools/smoke.sh player/target/release/amoled
set -uo pipefail
cd "$(dirname "$0")/.."
amoled=$1
export AMOLED_HOME
gallery=yes
if [ -e dist/index.sig ]; then export AMOLED_GALLERY="$PWD/dist"
elif ! curl -fsSo /dev/null https://ege-bulut.github.io/amoled-live/index.sig; then gallery=; echo "no gallery yet: downloads are not tested"; fi
AMOLED_HOME=$(mktemp -d)
command -v cygpath >/dev/null && AMOLED_HOME=$(cygpath -m "$AMOLED_HOME")
log="$AMOLED_HOME/smoke.log"
fail() { echo "FAIL $*"; cat "$log"; kill "$pid" 2>/dev/null; exit 1; }
alive() { kill -0 "$pid" 2>/dev/null || fail "$1"; }

"$amoled" app > "$log" 2>&1 & pid=$!
if [ $gallery ]; then
  for _ in $(seq 60); do [ -e "$AMOLED_HOME/index-issued" ] && break; sleep 0.5; done
  [ -e "$AMOLED_HOME/index-issued" ] || fail "the page never asked for the gallery"
else
  sleep 8
fi
if [ "$(uname)" = Darwin ]; then
  for _ in 1 2 3; do
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true"; sleep 0.7
    alive "gaining focus"
    osascript -e 'tell application "Finder" to activate'; sleep 0.7
    alive "losing focus"
  done
fi
sleep 2; alive "app window"
kill "$pid"; wait "$pid" 2>/dev/null
echo "ok   app window"

visor=wallpapers/visor widow=wallpapers/widow-walk
if [ $gallery ]; then
  visor=$("$amoled" get visor 2>> "$log") && widow=$("$amoled" get widow-walk 2>> "$log") || fail "install"
fi
"$amoled" set "$visor" >> "$log" 2>&1 || fail "set"
"$amoled" run >> "$log" 2>&1 & pid=$!
sleep 4; alive "player"
"$amoled" set "$widow" >> "$log" 2>&1; sleep 3; alive "changing the wallpaper"
"$amoled" pause; sleep 1; alive "pause"; "$amoled" resume; sleep 1; alive "resume"
kill "$pid"; wait "$pid" 2>/dev/null
echo "ok   desktop player"
[ -s "$log" ] && cat "$log"
rm -r "$AMOLED_HOME"
