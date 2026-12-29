---
name: make-wallpaper
description: Make or fix an amoled-live wallpaper. Covers wallpaper.json, the shader functions and uniforms, memory between frames, pointer and clicks, performance, and how to look at the result without a screen. Use for any new wallpaper, and before the ascii-art, remix or pictures skills.
---

# Make a wallpaper

## 1. Decide what it is before writing code

Write one sentence: what is on screen, what moves, and what it does when someone touches it. If the sentence would fit a hundred other wallpapers ("glowing particles float around"), it is not decided yet.

Two choices help on this kind of screen:

- **One light source.** Pick the single thing that gives light: a candle, a searchlight, a lamp that follows the pointer. Everything it does not reach stays black, which looks right on AMOLED and costs nothing.
- **Off centre.** People keep icons and windows on their desktop. Leave a calm area, and do not put the subject in the exact middle by habit.

## 2. Start from a working example

`amoled new my-id --by "Name"` draws pixels. Add `--ascii` to draw characters.

### wallpaper.json

```json
{
  "format": 1,
  "id": "my-id",
  "title": "My Title",
  "author": "Name",
  "description": "One or two sentences. Say how it reacts.",
  "categories": ["abstract"],
  "styles": ["minimal"],
  "tags": ["rain", "interactive"],
  "license": "CC-BY-4.0",
  "draws": "pixels",
  "fps": 30,
  "scale": 0.75,
  "poster": 6,
  "params": [
    {"name": "speed", "label": "Speed", "type": "float", "default": 0.4, "min": 0, "max": 2},
    {"name": "tint", "label": "Tint", "type": "color", "default": "#7aa2ff"},
    {"name": "fog", "label": "Fog", "type": "bool", "default": true}
  ]
}
```

- `categories` (1 to 3): ascii-art, abstract, space, nature, geometric, fluid, retro, typographic, data, organic.
- `styles` (1 to 3): minimal, neon, monochrome, cinematic, glitch, soft, technical, psychedelic.
- `scale` is the render size for pixel wallpapers. Soft images look the same at 0.5 and cost a quarter.
- `rows` is the number of character rows along the short side, 24 to 200. Required with `"draws": "cells"`. On a pixel wallpaper it turns the ASCII conversion on.
- `paper` (0 to 0.6) tints the cell behind each character. Only for colourful ones.
- `glow` (0 to 1.5, `cells` or `rows` only) lets characters brighter than about 0.5 throw light on what is around them. It costs almost nothing. 0.4 suits lit objects, 0.9 a lamp or a fire in the dark. A light source needs a few bright characters side by side: a single one is too small to glow.
- `poster` is the second shown in the gallery. Choose a good moment.
- `params` (up to 16) become sliders in the app and `p_speed`, `p_tint`, `p_fog` in the shader. Expose what a person would want to change: colour, pace, amount.

### shader.glsl

GLSL 4.50. Write one function:

```glsl
vec3 wallpaper(vec2 uv)   // "draws": "pixels", returns a colour
vec4 cell(vec2 uv)        // "draws": "cells", returns colour and character code
```

`uv` is 0,0 in the middle and runs -1 to 1 along the short side. The long side goes further: `view()` gives half the visible size. Phones are tall, so test `view().x < 1.2` and move things when needed. Three monitors side by side make one picture of about 48:9 (`view().x` near 5.3) when a person spreads a wallpaper over them: let the scene go on out there instead of ending at 16:9. Tag it `wide` if it was composed for that.

| Name | Meaning |
|---|---|
| `u_time` | Seconds. Restarts at 4096 behind a fade |
| `u_dt` | Seconds since the last frame |
| `u_day` | Local time of day: 0 midnight, 0.5 noon |
| `u_pointer`, `has_pointer()` | Pointer in `uv` units. False on phones at rest |
| `u_down` | Button or finger is down |
| `u_click`, `u_click_age` | Last click, and seconds since. Very large before the first |
| `u_resolution` | Pixels |

Helpers: `hash1 hash2 noise fbm rot smin sd_box sd_seg sd_box3 sd_capsule sd_ellipsoid view`. The source is `player/runtime/lib.glsl`.

### state.glsl, when something must remember

```glsl
vec4 state(int x, int y)  // runs for each of 64 x 64 slots, once per frame
```

`mem(x, y)` reads the previous frame here, and the new one in `shader.glsl`. All slots start at 0, so use one value as a "born" flag. Give each thing its own slot and write the layout in a comment at the top. `wallpapers/widow-walk` is the reference: a spider that walks, steps and spins.

- A click is new when `u_click_age < u_dt`.
- If a click makes light, accept one only after a pause, here in `state.glsl`, so fast clicking cannot strobe.
- Constants used by both files go in `common.glsl`.

## 3. Look, change, look

```sh
amoled render my-id -t 2,5,9,20 -o look.png
amoled render my-id -t 4 --pointer=-0.5,0@0 --pointer=0.8,0.3@3 -o pointer.png
amoled render my-id -t 1,2,4 --click=0.3,-0.2@0.5 -o click.png
amoled render my-id -t 5 -s 1080x2400 -o phone.png
amoled render my-id -t 5 -s 2880x540 -o three-screens.png
amoled render my-id -t 5 --set speed=2 --set tint=#ff0000 -o params.png
```

Open each PNG. Ask: is the subject recognisable at a glance? Is it too dark to read, or grey where it should be black? Does it still work at the ends of each slider? With a person at the screen, `amoled preview my-id` reloads on every save.

## 4. Make it cheap

`amoled check` prints milliseconds per frame at 1080p. Under 1 ms on a laptop is good, and over 3 ms needs a reason. In order of effect:

1. Draw characters, or lower `scale`.
2. Return early for areas that are black.
3. Fewer ray-march steps, with a larger hit distance.
4. Lower `fps`. Slow scenes look fine at 20.

Loops need a fixed upper limit.

## 5. Finish

`amoled check` passes, you have looked at desktop and phone renders, the description says how it reacts, and the poster second shows it at its best. Publishing is in the remix-wallpaper skill.

## When it does not compile

Errors name your file and line. Common causes: `1` where a float is needed, a missing semicolon on the line before, a function used above its definition, or a name that already exists in `lib.glsl`.
