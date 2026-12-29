// Draws the character grid. This is the only full-resolution work an ASCII
// wallpaper does: two texture reads per pixel, and none for the blank cells.
void main() {
    vec2 at = (gl_FragCoord.xy + G[4].zw - G[3].xy) / G[3].zw;
    vec4 c = texelFetch(sampler2D(al_a, al_s), ivec2(floor(at)), 0);
    float id = floor(c.a * 255.0 + 0.5) - 32.0;
    vec3 rgb = vec3(0.0);
    if (id > 0.5) {
        vec2 f = fract(at);
        if (G[1].w > 0.5) f.y = 1.0 - f.y;
        f = clamp(f, vec2(1.0 / 64.0, 1.0 / 128.0), vec2(63.0 / 64.0, 127.0 / 128.0));
        vec2 tile = vec2(mod(id, 16.0), floor(id / 16.0));
        float d = textureLod(sampler2D(al_b, al_s), (tile + f) / vec2(16.0, 6.0), 0.0).r;
        // The atlas stores distance over 8 of 64 texels per cell height.
        float px = (d - 0.5) * 16.0 / 64.0 * G[3].w;
        // Small characters lose ink to antialiasing, so their strokes get heavier.
        float weight = 0.5 + 0.35 * smoothstep(26.0, 10.0, G[3].w);
        rgb = c.rgb * mix(G[4].y, 1.0, clamp(px + weight, 0.0, 1.0)) * al_fade();
    }
    if (al_glow > 0.0) {
        vec2 cells = vec2(textureSize(sampler2D(al_a, al_s), 0));
        vec3 light = textureLod(sampler2D(al_c, al_s), at / vec2(ceil(cells.x / 2.0) * 2.0, cells.y), 0.0).rgb;
        // The fixed noise hides the steps of a dark gradient. What is left of the light
        // far out is cut to true black, so those pixels stay off.
        float grain = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
        rgb += max(light * light * al_glow * al_fade() - (1.5 + grain) / 255.0, vec3(0.0));
    }
    al_out = vec4(rgb, 1.0);
}
