// Memory written by state.glsl on the previous step, 64 x 64 texels of 4 floats.
vec4 mem(int x, int y) { return texelFetch(sampler2D(al_a, al_s), ivec2(x, y), 0); }
// Character code at a column and row of art.txt. Row 0 is the first line. 32 outside.
float art(int col, int row) {
    ivec2 size = textureSize(sampler2D(al_b, al_s), 0);
    if (col < 0 || row < 0 || col >= size.x || row >= size.y) return 32.0;
    return floor(texelFetch(sampler2D(al_b, al_s), ivec2(col, row), 0).r * 255.0 + 0.5);
}
// One of layer0.png to layer3.png, scaled to cover the screen. Alpha is kept, so
// shift `uv` a little per layer for parallax.
vec4 layer(int i, vec2 uv) {
    vec2 size = vec2(textureSize(sampler2D(al_c, al_s), 0));
    size.y /= max(G[4].x, 1.0);
    vec2 view = G[0].xy / min(G[0].x, G[0].y);
    vec2 at = 0.5 + uv * vec2(0.5, -0.5) * min(size.x / view.x, size.y / view.y) / size;
    at = clamp(at, 0.5 / size, 1.0 - 0.5 / size);
    return textureLod(sampler2D(al_c, al_s), vec2(at.x, (at.y + float(i)) / max(G[4].x, 1.0)), 0.0);
}
// Current frame of an imported image, GIF or video, scaled to cover the screen.
vec3 media(vec2 uv) {
    vec2 size = vec2(textureSize(sampler2D(al_c, al_s), 0));
    vec2 view = G[0].xy / min(G[0].x, G[0].y);
    float fit = min(size.x / view.x, size.y / view.y);
    vec2 at = 0.5 + uv * 0.5 * fit / size;
    return textureLod(sampler2D(al_c, al_s), vec2(at.x, 1.0 - at.y), 0.0).rgb;
}
