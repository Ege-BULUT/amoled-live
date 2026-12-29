// Distance-like test for an ellipse turned by a: below 1 is inside.
float leaf(vec2 p, vec2 c, vec2 r, float a) { return length((rot(-a) * (p - c)) / r); }

vec4 cell(vec2 uv) {
    vec2 cs = cell_size();
    vec2 lamp = mem(0, 0).xy;
    float hum = 0.93 + 0.07 * noise(vec2(u_time * 14.0, 0.0));
    float d = length(uv - lamp);
    float light = hum * (0.19 / (0.09 + d * d) + 0.16) * smoothstep(2.6, 0.3, d);

    // Moths, nearest first.
    for (int i = 0; i < MOTHS; i++) {
        float size = span(i);
        vec4 m = mem(i, 1);
        vec2 q = uv - m.xy;
        if (dot(q, q) > size * size * 1.7) continue;
        float n = float(i);
        q = rot(-mem(i, 2).x) * q / size;
        float beat = sin(u_time * (17.0 + 9.0 * hash1(n + 11.0)) * p_frenzy + n * 2.0);
        float open = 0.42 + 0.58 * (0.5 + 0.5 * beat);
        vec2 w = vec2(q.x, abs(q.y) / open);
        float body = length(vec2((q.x + 0.12) / 0.42, q.y / 0.13));
        float fore = leaf(w, vec2(0.2, 0.55), vec2(0.21, 0.6), 0.3) + 0.5 * max(w.x - 0.34 - 0.1 * w.y, 0.0);
        float hind = leaf(w, vec2(-0.36, 0.33), vec2(0.21, 0.36), -0.6);
        vec3 pale = mix(p_dust, p_bulb, 0.35);
        float tilt = 0.95 + 0.4 * open;
        float lit = min(light, 1.35) * tilt;
        // Feelers.
        vec2 f = vec2(q.x - 0.3, abs(q.y));
        if (body >= 1.0 && fore >= 1.0 && sd_seg(f, vec2(0.0, 0.03), vec2(0.26, 0.2)) < 0.4 * cs.y / size) return vec4(pale * lit * 0.8, 39.0);
        if (body < 1.0) {
            float fur = fract((q.x + 0.12) * 5.0);
            return vec4(pale * lit * (q.x > 0.12 ? 1.25 : 0.85), q.x > 0.2 ? 79.0 : fur < 0.5 ? 72.0 : 61.0);
        }
        if (fore < 1.0) {
            // One dark-ringed eye on each forewing, a pale band, a ragged dark hem.
            float eye = length((w - vec2(0.2, 0.64)) / vec2(0.09, 0.13));
            if (eye < 0.55) return vec4(p_bulb * lit * 1.3, 111.0);
            if (eye < 1.15) return vec4(pale * lit * 0.22, 46.0);
            if (fore > 0.84) return vec4(pale * lit * 0.55, w.x > 0.14 ? 34.0 : 58.0);
            float band = abs(w.y - 0.32 - 0.3 * w.x);
            return vec4(pale * lit * (band < 0.07 ? 1.25 : 0.78), band < 0.07 ? 56.0 : fract(w.y * 7.0 + w.x * 3.0) < 0.5 ? 37.0 : 115.0);
        }
        if (hind < 1.0) return vec4(pale * lit * (hind > 0.8 ? 0.4 : 0.62), hind > 0.8 ? 126.0 : fract(w.y * 6.0) < 0.5 ? 58.0 : 59.0);
    }

    // The bulb, drawn by hand in art.txt, and the flex it hangs from.
    vec2 corner = lamp + vec2(-3.0 * cs.x, 3.0 * cs.y);
    float glass = sprite(uv, corner, 0, 0, 7, 6);
    if (glass != 32.0) return vec4(mix(p_bulb, vec3(1.0), glass == 87.0 ? 0.9 : 0.2) * hum, glass);
    // Short rays, as a child would draw them, breathing with the mains.
    vec2 out_dir = uv - lamp;
    float spoke = fract(atan(out_dir.y, out_dir.x) / 6.2831853 * 16.0 + 0.5);
    float tip = 0.17 + 0.05 * noise(vec2(floor(atan(out_dir.y, out_dir.x) / 6.2831853 * 16.0 + 0.5) * 3.0, u_time * 1.5));
    if (d > 0.115 && d < tip && abs(spoke - 0.5) * d * 0.3927 < 0.55 * cs.x) return vec4(p_bulb * (1.0 - smoothstep(0.1, 0.22, d)) * 1.1 * hum, stroke(out_dir));
    vec2 hook = vec2(mix(lamp_home().x, lamp.x, 0.35), view().y + 0.05);
    vec2 cap = lamp + vec2(0.5 * cs.x, 3.5 * cs.y);
    if (uv.y > cap.y && on_line(uv, cap, hook)) return vec4(vec3(0.5, 0.46, 0.4) * (0.3 + min(light, 1.0) * 0.6), stroke(hook - cap));

    // Wing dust, sinking through the light.
    vec2 g = vec2(floor(uv.x / cs.x), 0.0);
    float lane = hash1(g.x + 0.5);
    float y = uv.y / cs.y + u_time * (1.6 + 2.6 * lane) + lane * 300.0;
    float grain = hash2(vec2(g.x, floor(y)));
    float drift = 0.5 + 0.5 * sin(u_time * (0.8 + lane) + grain * 700.0);
    if (grain > 0.985) {
        float l = light * drift * 0.85;
        if (l > 0.04) return vec4(mix(p_dust, p_bulb, 0.5) * min(l, 0.9), l > 0.35 ? 42.0 : l > 0.14 ? 39.0 : 46.0);
    }
    return vec4(0.0, 0.0, 0.0, 32.0);
}
