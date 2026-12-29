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

rm -rf "$amoled.WebView2" "$amoled.exe.WebView2" # older builds left it here, and CI caches the build folder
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
[ -e "$amoled.WebView2" ] || [ -e "$amoled.exe.WebView2" ] && fail "the webview keeps its files next to the program"
echo "ok   app window"

visor=wallpapers/visor widow=wallpapers/widow-walk
if [ $gallery ]; then
  visor=$("$amoled" get visor 2>> "$log") && widow=$("$amoled" get widow-walk 2>> "$log") || fail "install"
fi
"$amoled" set "$visor" >> "$log" 2>&1 || fail "set"
"$amoled" run >> "$log" 2>&1 & pid=$!
# A sleeping Mac has no screens to put a window on. This wakes them, it does not unlock.
[ "$(uname)" = Darwin ] && caffeinate -u -t 15 &
sleep 4; alive "player"
if [ "$(uname)" = Darwin ]; then
  # Every screen has a wallpaper window of exactly its size.
  osascript -l JavaScript - "$pid" <<'JXA' || fail "wallpaper windows do not match the screens"
ObjC.import('AppKit'); ObjC.import('CoreGraphics');
function run([pid]) {
  const screens = $.NSScreen.screens.js.map(s => s.frame), top = screens[0].size.height;
  const want = screens.map(f => [f.origin.x, top - f.origin.y - f.size.height, f.size.width, f.size.height].join(' ')).sort();
  const all = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(0, 0)));
  const have = all.filter(w => w.kCGWindowOwnerPID == pid && w.kCGWindowIsOnscreen && w.kCGWindowLayer < -1000)
    .map(w => w.kCGWindowBounds).map(b => [b.X, b.Y, b.Width, b.Height].join(' ')).sort();
  if (want.join() !== have.join()) throw new Error(`screens: ${want}, windows: ${have}`);
  return `ok   wallpaper on ${have.length} screen(s): ${have.join(', ')}`;
}
JXA
fi
"$amoled" set "$widow" >> "$log" 2>&1; sleep 3; alive "changing the wallpaper"
"$amoled" pause; sleep 1; alive "pause"; "$amoled" resume; sleep 1; alive "resume"
kill "$pid"; wait "$pid" 2>/dev/null
echo "ok   desktop player"
# The lock screen's program, started the way Windows does it. MSYS would turn /s into a path.
saver="$AMOLED_HOME/amoled-live.scr"
program=$amoled; [ -e "$amoled.exe" ] && program=$amoled.exe # without .exe here, MSYS adds it to the copy
cp "$program" "$saver"
MSYS2_ARG_CONV_EXCL='*' "$saver" /s >> "$log" 2>&1 & pid=$!
sleep 4; alive "screen saver"
kill "$pid"; wait "$pid" 2>/dev/null
echo "ok   screen saver"
if command -v reg > /dev/null; then # Windows: switched on it is the one, switched off the old choice is back
  chosen() { reg query 'HKCU\Control Panel\Desktop' | grep -iE 'scrnsave|screensave'; }
  before=$(chosen)
  "$amoled" lockscreen on >> "$log" 2>&1 && chosen | grep -q 'amoled-live\.scr' || fail "switching the lock screen on"
  "$amoled" lockscreen off >> "$log" 2>&1 && [ "$(chosen)" = "$before" ] || fail "switching the lock screen off"
  echo "ok   lock screen on and off"
fi
[ -s "$log" ] && cat "$log"
rm -rf "$AMOLED_HOME" || true # on Windows the webview may still hold its files
