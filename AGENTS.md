# amoled-live, for agents

Live wallpapers that are data plus GPU shaders, drawn by one small player on macOS, Windows, Linux and Android. This repository is also the marketplace: every wallpaper is a folder in `wallpapers/`, and the public gallery is built from `main`.

You can make a wallpaper, remix one, or turn a picture into one with nothing but text files and the `amoled` command.

## Pick the skill first

| Task | Read |
|---|---|
| Make a new wallpaper, or fix one | [skills/make-wallpaper](skills/make-wallpaper/SKILL.md) |
| Draw with characters | [skills/ascii-art](skills/ascii-art/SKILL.md), after make-wallpaper |
| Change an existing one and share it | [skills/remix-wallpaper](skills/remix-wallpaper/SKILL.md) |
| Start from a photo, GIF, video or cut-out layers | [skills/pictures-and-layers](skills/pictures-and-layers/SKILL.md) |

## The loop

```sh
amoled new night-rain --by "Your Name" --ascii   # a small working example
amoled render night-rain -t 2,5,9 -o look.png    # look at it: open the PNG, really
amoled check night-rain                          # compiles for every platform, measures cost and pixels off
amoled render night-rain -s 1080x2400 -o phone.png
```

`render` needs no window, so it works over SSH and in CI. Never call a wallpaper done from its code: look at the pictures. `amoled <command> --help` lists every option, and `search --json` is meant for you.

No binary yet? `cd player && cargo build --release`, then use `player/target/release/amoled`.

## Rules that the checks enforce

- A folder holds only `wallpaper.json`, `shader.glsl`, `state.glsl`, `common.glsl`, `art.txt`, `media.bin` and `layer0.png` to `layer3.png`.
- The folder name equals the `id`.
- Shaders have no `#` directives and no names starting with `al_`.
- Licences are CC0-1.0, CC-BY-4.0 or CC-BY-SA-4.0, so that anyone may remix.
- A remix sets `remixOf`. An original's `author` is the GitHub account that sends it.

## Rules that only you can keep

- **Black means off.** On an AMOLED screen a black pixel uses no power. Unless the wallpaper is meant to be colourful, keep most of the screen at exactly 0.
- **No strobing.** People have photosensitive epilepsy. Never flash a large area more than once a second, and let flashes fade.
- **Nothing you have no right to.** No logos, characters, photos or art that belong to someone else. No hate symbols, including historical ones.
- **Ask before you publish.** `amoled publish` makes a wallpaper public. Show the person the render and get a yes first.

## Working on the code

| Path | What it is |
|---|---|
| `player/src/format.rs` | The wallpaper format, its validation and shader compilation |
| `player/src/gpu.rs` | The passes, on wgpu |
| `player/runtime/*.glsl` | Code placed around every author shader. `lib.glsl` is the helper library |
| `player/src/player.rs`, `screens.rs`, `src/host/` | Desktop windows, several monitors, pausing, pointer |
| `player/src/pack.rs` | Packages, signatures, fingerprints. Read its header before touching security |
| `player/src/lockscreen.rs`, `player/saver/` | The lock screen: a screen saver on macOS (a web view with `site/engine.js`) and on Windows (the player itself) |
| `player/src/update.rs`, `Update.kt` | Self-update from the signed list of the newest release |
| `player/src/app.rs`, `tray.rs`, `site/` | The app window, the tray icon, and the page the app shares with the public gallery |
| `landing/` | The front page of the website. Each section is lit by a real wallpaper from the gallery |
| `android/` | The Android app |
| `relay/` | Turns an anonymous remix into a pull request |
| `tools/` | CI helpers and their tests, `release.sh` for the downloads, `previews.sh` for the small moving pictures |

`site/engine.js` and the Android renderer repeat the passes of `gpu.rs`. Change all three together.

Tests: `cd player && cargo test`, then `npm test`, `tools/app-test.sh` and `tools/drive-page.js`, which need a signed `dist/` from `amoled index` and `tools/sign.js`. `tools/smoke.sh` opens the real windows for a few seconds.

A release: raise the version in `player/Cargo.toml`, commit, push the tag `v<version>`. The workflow builds and publishes everything.
