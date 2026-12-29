---
name: pictures-and-layers
description: Turn an image, GIF or video into an amoled-live ASCII wallpaper, or build a layered parallax scene from cut-out pictures. Covers amoled import, choosing size and contrast, layer files, and removing backgrounds with bgrm. Use when the user has a picture or clip, or asks for parallax or layers.
---

# Pictures, video and layers

Ask where a picture comes from. Publish only what the person made or has the rights to. Their own desktop is their own business.

## Picture, GIF or video to ASCII

```sh
amoled import cat.gif neon-cat --by "Name" --rows 100
```

- Reads PNG, JPEG, WebP, GIF and more. The command line needs `ffmpeg` for video, and the desktop app does not.
- `--rows` is the ASCII canvas size. It stays adjustable later, because the frames are stored as small pictures.
- `--size` is the longest stored side, `--fps` and `--seconds` bound a clip. The limit is 24 MB of raw frames.
- `--pixels` keeps it a picture.

The result is a normal wallpaper folder with sliders for brightness, contrast, colour and black point. For AMOLED, raise the black point until the background is really off, then check the share of pixels off with `amoled check`.

To go further, edit `shader.glsl`: `media(uv)` returns the current frame. Bend `uv` for ripples, mix in `noise`, or light the picture from the pointer.

Any pixel wallpaper can also become ASCII: add `"rows": 90` to its `wallpaper.json`.

## Layers and parallax

Save up to four PNG files of the same size with transparency as `layer0.png` (far) to `layer3.png` (near). Heights together may not pass 4096, so four layers can be 1024 tall.

```glsl
vec3 wallpaper(vec2 uv) {
    vec2 look = has_pointer() ? u_pointer : vec2(sin(u_time * 0.1), 0.0);
    vec3 c = vec3(0.0);
    for (int i = 0; i < 3; i++) {
        // Near layers move more. The slight zoom hides their edges.
        vec4 l = layer(i, uv * 0.94 + look * 0.012 * float(i + 1));
        c = mix(c, l.rgb, l.a);
    }
    return c;
}
```

Fill what was hidden behind each cut-out, or a hole appears when the layers move.

### Cutting things out

[bgrm](https://bgrm.vercel.app) removes the background from a photo on the person's own computer: nothing is uploaded, and it saves a transparent PNG at full size. There is also an [app](https://github.com/Ege-BULUT/bgrm-app). It has no command line, so use it through a browser you can control, or ask the person to run it and give you the PNG. The smart lasso in the app separates single objects, which is what layers need.
