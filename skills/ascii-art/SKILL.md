---
name: ascii-art
description: Draw amoled-live wallpapers with characters. Covers choosing characters for material and direction, unbroken thin lines, drawn sprites in art.txt, and lighting 3D shapes on a character grid. Use with make-wallpaper whenever "draws" is "cells" or the category is ascii-art.
---

# ASCII wallpapers

With `"draws": "cells"` the shader runs once per character, not once per pixel: about 17,000 times a frame at 96 rows on a 16:9 screen, against two million. You can afford real 3D, and most of the screen is black by nature.

`vec4 cell(vec2 uv)` returns colour in `rgb` and a character code in `a`. Return `vec4(0.0, 0.0, 0.0, 32.0)` for nothing.

## Characters are the material

The default is one brightness ramp for everything. It makes every subject look like the same filter. Choose a small vocabulary per material instead, and use the ramp only for smooth curved surfaces:

| Material | Characters |
|---|---|
| Dressed stone | `_` and `\|` as joints on fixed rows, `.` `:` for a few rough blocks |
| Water | `~` `-` broken up by noise |
| Chain mail | alternating `o` and `8` |
| Thread, wire, rope | direction strokes, see below |
| Rain | `/` `'` `\|` following the fall |
| Lacquer, wet things | `:` body, `#` rim, one `@` highlight |

- `ramp(x)` maps 0..1 to 16 characters of matching ink, blank to `@`.
- Set colour and character separately. Dim colour with a dense character reads as a dark solid, bright colour with a thin one as a glint.
- Characters cover about a fifth of their cell, so scenes come out darker than you expect. Light them more than you would a normal image.

## Thin lines

A line drawn by distance alone breaks up between cells. Use:

```glsl
if (on_line(uv, a, b)) code = line_code(uv, a, b);
```

`on_line` is true for an unbroken chain of cells. `line_code` picks `/ | \` by direction, and `_ - '` by height inside the cell, which makes shallow lines three times smoother. `stroke(direction)` gives only the direction character. For curves, pass two points on the local tangent. `cell_size()` is one character in `uv` units.

## Drawn sprites

Put drawings in `art.txt` (printable ASCII, up to 512 x 512) and place blocks of them:

```glsl
float c = sprite(uv, position, column, row, width, height);
if (c != 32.0) return vec4(p_ink, c);
```

Sprites snap to the grid, so they keep their shape while they move. Stack animation frames downwards and choose the row from `u_time`. Drawing by hand suits small figures. For large ones, computed shapes look better.

## 3D

Ray march once per cell, 50 to 90 steps. Then:

- One light with real falloff. A faint cold rim on the far side keeps the outline readable.
- Disturb the normal with `noise` so metal looks hammered, not poured.
- Give details their own character: rivets `O`, holes `.`, eyes `o`.
- Details under two cells wide vanish. Make them larger than life or leave them out.

`wallpapers/visor` is a short example.

## Size

`rows` is the canvas size, and people can change it with a slider. 80 to 110 suits most scenes. Render once at `--rows 50` and once at `--rows 150`, and base thickness on `cell_size()` where a line must stay one character wide.
