<p align="center">
  <a href="https://amoled-live.vercel.app"><img src="docs/logo.png" alt="amoled-live" width="820"></a>
</p>

<p align="center">
  <b>Live wallpapers for AMOLED screens.</b><br>
  They react to your mouse, leave most of the screen black, and run on macOS, Windows, Linux and Android.
</p>

<p align="center">
  <a href="https://github.com/Ege-BULUT/amoled-live/actions/workflows/code.yml"><img alt="Tests" src="https://img.shields.io/github/actions/workflow/status/Ege-BULUT/amoled-live/code.yml?branch=main&style=flat-square&label=tests&labelColor=000000&color=1d8a74"></a>
  <a href="https://github.com/Ege-BULUT/amoled-live/releases/latest"><img alt="Release" src="https://img.shields.io/github/v/release/Ege-BULUT/amoled-live?style=flat-square&labelColor=000000&color=d8321f"></a>
  <img alt="Platforms" src="https://img.shields.io/badge/macOS%20%C2%B7%20Windows%20%C2%B7%20Linux%20%C2%B7%20Android-native-2350c4?style=flat-square&labelColor=000000">
  <img alt="Rust" src="https://img.shields.io/badge/Rust-2024-eba52c?style=flat-square&logo=rust&labelColor=000000">
  <a href="LICENSE"><img alt="MIT" src="https://img.shields.io/badge/license-MIT-f1e7d6?style=flat-square&labelColor=000000"></a>
</p>

<p align="center">
  <a href="https://amoled-live.vercel.app">Website</a> ·
  <a href="https://amoled-live.vercel.app/gallery.html">Gallery</a> ·
  <a href="#install">Install</a> ·
  <a href="#make-one">Make one</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#command-line">Command line</a>
</p>

<p align="center"><img src="docs/tour.gif" alt="Five wallpapers following the mouse: the Moon going into eclipse, paper marbling, a flower painting that turns into letters, a spider on its web, and butterflies" width="860"></p>

## Why

A black pixel on an AMOLED screen is switched off and uses no power. A wallpaper drawn on black can move all
day and still leave most of the screen dark.

Many live wallpapers are a video, or a web page running behind your icons. Here a wallpaper is a small GPU
program, and one light player draws it. The marbling above is a 12 KB file.

## Features

- **They notice you.** The mouse is the Sun over the Moon, the candle in front of the painting, the comb in the
  paint. Sixteen of the twenty wallpapers react to it.
- **Light.** On an M1 the wallpapers take between 0.4 and 2.4 ms to draw a frame at 1080p. The player uses about
  80 MB of memory with two screens on a Mac.
- **Quiet when you work.** The player stops drawing while windows cover the desktop, on a Mac also when the screen
  is locked, and it slows down on battery.
- **ASCII art.** Most of the gallery is drawn with characters. A switch turns any other wallpaper into letters too,
  with a slider for their size.
- **Your own pictures.** Give it a photo, a GIF or a video and it makes an ASCII wallpaper out of it.
- **Several monitors.** One wallpaper for each screen, or one spread across all of them. The tag `wide` finds the
  ones composed for three screens.
- **Search and filters.** Search by what you want to see ("slow rain"), or filter by category, style and tag.
- **Made to be changed.** Every wallpaper has its own colours and sliders, and its source is open for a remix.
- **Good with coding agents.** An agent can write a wallpaper, render it and look at the picture without a screen.
  [AGENTS.md](AGENTS.md) and [skills/](skills) tell it how.

## Screens

<table>
  <tr>
    <td width="33%"><img src="docs/siege-night.gif" alt="A trebuchet throws fire at a castle at night"><br><sub><b>Siege Night</b></sub></td>
    <td width="33%"><img src="docs/visor.gif" alt="A knight's helmet lit by a torch that follows the mouse"><br><sub><b>Visor</b></sub></td>
    <td width="33%"><img src="docs/leaf-road.gif" alt="Leafcutter ants carry leaves and petals along a branch"><br><sub><b>Leaf Road</b></sub></td>
  </tr>
  <tr>
    <td><img src="docs/iaijutsu.gif" alt="A samurai in armour under a thin moon, light running along his sword"><br><sub><b>Iaijutsu</b></sub></td>
    <td><img src="docs/moth-lamp.gif" alt="Moths circle a hanging bulb that follows the mouse"><br><sub><b>Moth Lamp</b></sub></td>
    <td><img src="docs/vesper-rose.gif" alt="A rose window throws coloured light on the floor"><br><sub><b>Vesper Rose</b></sub></td>
  </tr>
  <tr>
    <td colspan="3"><img src="docs/gallery.jpg" alt="The gallery: filters on the left, wallpapers in the middle, colours and sliders of the chosen one on the right"></td>
  </tr>
</table>

All twenty move in the [gallery](https://amoled-live.vercel.app/gallery.html), in your browser.

## Install

Download the file for your system from [Releases](https://github.com/Ege-BULUT/amoled-live/releases/latest).

| System | Installer | Without installing |
| --- | --- | --- |
| macOS 13 or later, Apple silicon and Intel | `mac.dmg` | `mac-portable.zip` |
| Windows 10 or later | `windows-setup.exe` | `windows-portable.zip` |
| Debian and Ubuntu, X11 | `linux.deb` | `linux-portable.zip` |
| Android 8 or later | `android.apk` | |

The app is not registered with Apple or Microsoft, so you get a warning the first time you open it. On a Mac, open
System Settings, Privacy & Security, and choose **Open Anyway**. On Windows, choose **More info**, then **Run
anyway**. `SHA256SUMS` on the release page lets you check a download. The app
updates itself after that, except for the `.deb`, where it tells you that a new version is out.

Or build it yourself (current stable Rust; on Linux `tools/ci-setup.sh packages` installs the libraries it needs):

```sh
git clone https://github.com/Ege-BULUT/amoled-live
cd amoled-live/player
cargo build --release
./target/release/amoled
```

## Using it

1. **Discover** shows the gallery and **Installed** what is on this computer. Installed wallpapers have a green
   frame, and one click puts them on the desktop.
2. The panel on the right holds the colours and sliders of the chosen wallpaper. Right click a wallpaper for
   favourites and delete.
3. The small map above the gallery shows your monitors. Pick one to give it a wallpaper of its own.
4. **Settings** can put a wallpaper on the lock screen too. macOS plays it as a screen saver behind the password
   field, and you choose it once in System Settings. Windows plays it as a screen saver and asks for your password
   after it. Switching it off brings your old choice back. Linux has no common way for this.
5. Closing the window leaves the wallpaper running. The helmet in the menu bar (the tray on Windows and Linux) opens
   the app again, pauses the wallpaper, or exits and gives you your old desktop back.

Every start looks for new wallpapers. That downloads the list and a small picture of each new one, a few KB. A moving
picture of about 25 KB follows when you point at it. The wallpaper itself comes down only when you install it. The app also looks for a new version of itself
and installs it. The first window asks about that, and **Settings** changes it later.

The app window needs about 160 MB of memory on top of the player while it is open, and nothing once you close it.

## Make one

```sh
amoled new night-rain --by "Your Name" --ascii   # a small working example
amoled preview night-rain                        # a window that reloads whenever you save
amoled check night-rain                          # compiles it for every platform and measures it
```

`amoled remix <id>` copies one from the gallery to change, and `amoled import <file>` starts from a picture, a GIF or
a video. The details are in [skills/make-wallpaper](skills/make-wallpaper/SKILL.md).

To share it, open a pull request that adds your folder to `wallpapers/`, or let `amoled publish night-rain` do that
with your GitHub account (it uses the `gh` tool). It appears in the gallery once it is merged.

## How it works

```
wallpapers/night-rain/              one folder per wallpaper
├── wallpaper.json                  title, author, licence, tags, colours and sliders
├── shader.glsl                     the picture
├── state.glsl                      memory between frames, if it needs any
├── common.glsl                     code the two share
├── art.txt                         character art
├── media.bin                       a converted picture, GIF or video
└── layer0.png ... layer3.png       pictures
```

1. **Build.** After a merge, GitHub checks every folder, packs it, and signs the list of packages. That list is the
   gallery the website and the app read.
2. **Install.** The app checks the signature of the list and the fingerprint of the package, then translates the
   shader again on your computer before the graphics driver sees it.
3. **Draw.** The player draws into a window under your icons, with Metal, Direct3D 12 or Vulkan, and OpenGL ES on
   Android. An ASCII wallpaper runs its shader once per character instead of once per pixel.

Is it safe to install a stranger's wallpaper? A package can hold only the files listed above. It has no way to open
your files, use the network or run a program. The app refuses a list with a wrong signature, a list older than the last
one it saw, and a package that does not match its fingerprint. A shader that is too heavy is stopped. Packages are
signed, not encrypted: anyone can read the source of every wallpaper.

## Command line

The app covers everything a person needs. The same program works in a terminal:

```
amoled                      open the app
amoled search QUERY         search the gallery
amoled get ID               download a wallpaper
amoled set FOLDER           put a wallpaper folder on the desktop
amoled tune ...             change its colours and sliders while it runs
amoled pause | resume       freeze the desktop, or let it go on
amoled autostart on | off   show the wallpaper after every login
amoled new | remix | import start a wallpaper: empty, from the gallery, from a picture
amoled preview | render     look at it in a window, or as a PNG
amoled check                validate and measure it
amoled publish              send it to the gallery
```

`amoled help <command>` lists the options. `AMOLED_HOME` moves the settings to another folder.

## Status

| System | State |
| --- | --- |
| macOS | Used every day in development |
| Windows | Built and tested by machines only, not yet tried on a real desktop |
| Linux | X11 only. Built and tested by machines only, not yet tried on a real desktop |
| Android | Tested on an emulator with Android 16. On a real phone it installs and opens; setting the wallpaper there is not confirmed yet |

Sending a remix without a GitHub account is built but not switched on yet. Please
[open an issue](https://github.com/Ege-BULUT/amoled-live/issues) when something does not work on your computer.

## Licence

The code is under the [MIT licence](LICENSE). Each wallpaper names its own Creative Commons licence in
`wallpaper.json`. The bundled fonts keep theirs, next to the files.
