# amoled-live

Live wallpapers for macOS, Windows, Linux and Android, made for screens where black means off.

A wallpaper here is a small folder of text: a manifest and a GPU shader. There is no browser engine behind your desktop and no program inside a wallpaper. The first thirteen are ASCII art, where the shader runs once per character instead of once per pixel, so a frame takes about a millisecond on a laptop.

## Use it

```sh
cd player && cargo build --release
./target/release/amoled
```

This opens the app. **Discover** shows the gallery, **Installed** what is on this computer. Installed wallpapers have a green frame, and one click puts them on the desktop. Right click for favourites and delete. The panel on the right holds the sliders of the chosen wallpaper, including the size of the ASCII canvas.

**Make from a picture** turns an image, GIF or video into an ASCII wallpaper.

The player stops drawing when windows cover the desktop, and slows down on battery.

| System | State |
|---|---|
| macOS | Used in development |
| Windows | Compiles, not yet tried on a real desktop |
| Linux | X11 only, not yet tried on a real desktop |
| Android | In progress |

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
