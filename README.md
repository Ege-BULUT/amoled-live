# amoled-live

Live wallpapers for macOS, Windows, Linux and Android, made for screens where black means off.

**[See them move](https://amoled-live.vercel.app)** or [browse the gallery](https://amoled-live.vercel.app/gallery.html).

A wallpaper here is a small folder: a manifest, a GPU shader and sometimes a few pictures. There is no browser engine behind your desktop and no program inside a wallpaper. Many are ASCII art, where the shader runs once per character instead of once per pixel, so a frame takes well under a millisecond on a laptop.

## Use it

Get it from the [releases](https://github.com/Ege-BULUT/amoled-live/releases):

| System | Installer | Without installing |
|---|---|---|
| macOS 13 or later | `mac.dmg` | `mac-portable.zip` |
| Windows 10 or later | `windows-setup.exe` | `windows-portable.zip` |
| Debian, Ubuntu (X11) | `linux.deb` | `linux-portable.zip` |
| Android 8 or later | `android.apk` | |

The programs are not registered with Apple or Microsoft, which costs money every year, so both systems warn you the first time. On a Mac, open System Settings, Privacy & Security, and choose **Open Anyway**. On Windows, choose **More info**, then **Run anyway**. `SHA256SUMS` on the release page lets you check a download.

Or build it: `cd player && cargo build --release`, then `./target/release/amoled`.

**Discover** shows the gallery, **Installed** what is on this computer. Installed wallpapers have a green frame, and one click puts them on the desktop. Right click for favourites and delete. The panel on the right holds the sliders of the chosen wallpaper, including the size of the ASCII canvas.

**Make from a picture** turns an image, GIF or video into an ASCII wallpaper.

**Several monitors:** the small map above the gallery shows your screens. Pick one to give it a wallpaper of its own, or spread one wallpaper across all of them. The tag `wide` finds the ones composed for three screens.

Closing the window leaves the wallpaper running. The helm in the menu bar (the tray on Windows and Linux) opens the app again, pauses the wallpaper, or exits and gives you your old desktop back.

With two screens the player takes about 80 MB of memory on a Mac. The app window needs about 160 MB more while it is open, and nothing once you close it. The player stops drawing when windows cover the desktop, on a Mac also when the screen is locked, and slows down on battery.

| System | State |
|---|---|
| macOS | Used every day in development |
| Windows | Built and tested by machines only, not yet tried on a real desktop |
| Linux | X11 only. Built and tested by machines only, not yet tried on a real desktop |
| Android | Works on an emulator with Android 16, not yet tried on a real phone |

## Make one

```sh
amoled new night-rain --by "Your Name" --ascii
amoled preview night-rain          # reloads whenever you save
amoled check night-rain
amoled publish night-rain
```

Working with a coding agent? Point it at [AGENTS.md](AGENTS.md). It can write, render, look at and check a wallpaper without a screen.

## Share it

Everything lives in this repository, and nothing appears in the gallery before a maintainer merges it.

- A **remix** needs no account. Sign it with any name. It is listed under the original.
- An **original** comes from your GitHub account, and only that account can change it later.

## Is it safe to install a stranger's wallpaper?

- A package can hold only a fixed list of file types: text, shaders and pictures. Wallpapers cannot open files, use the network or run programs.
- Shaders are parsed and translated on your computer before they reach the graphics driver.
- The gallery's list is signed. The app refuses a list with a wrong signature, a list older than the last one it saw, and any package that does not match its fingerprint.
- A remix's fingerprint includes the fingerprint of the original, so its history cannot be rewritten quietly.
- A shader that is too heavy is stopped.

Packages are signed and checked, not encrypted: the source of every wallpaper is open, so that anyone can remix it.

## Licences

The code is under the [MIT licence](LICENSE). Each wallpaper names its own Creative Commons licence in `wallpaper.json`. The bundled fonts keep theirs, next to the files.
