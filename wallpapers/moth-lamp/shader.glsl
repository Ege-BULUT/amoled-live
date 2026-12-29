// How far p lies to the left of the line from a to b.
float side(vec2 p, vec2 a, vec2 b) { vec2 d = normalize(b - a); return d.x * (p.y - a.y) - d.y * (p.x - a.x); }
// A moth seen from above, flying to the right, one wing length long. y is mirrored.
const vec2 ROOT = vec2(0.24, 0.05);
const vec2 TIP = vec2(0.4, 1.02);
const vec2 HEEL = vec2(-0.14, 0.74);

vec4 cell(vec2 uv) {
    vec2 cs = cell_size();
    vec2 lamp = mem(0, 0).xy;
    float hum = 0.93 + 0.07 * noise(vec2(u_time * 14.0, 0.0));
    vec2 b = uv - lamp;
    float d = length(b);
    float light = hum * (0.24 / (0.09 + d * d) + 0.24) * smoothstep(2.6, 0.3, d);

    // The bulb: hot in the middle, amber at the glass, and big enough to glow.
    vec4 bulb = vec4(0.0, 0.0, 0.0, 32.0);
    float glass = smin(d - 0.074, sd_box(b - vec2(0.0, 0.08), vec2(0.022, 0.035)), 0.06);
    if (abs(b.x) < 0.03 && b.y > 0.105 && b.y < 0.165) bulb = vec4(vec3(0.62, 0.55, 0.42) * (0.75 - abs(b.x) * 14.0), 61.0);
    else if (glass < 0.0) {
        bool wire = abs(b.y - 0.012) < cs.y * 0.5 && abs(b.x) < cs.x * 2.5;
        bulb = vec4(mix(p_bulb, vec3(1.0), smoothstep(0.0, 0.06, -glass) * 0.8) * hum, wire ? 87.0 : glass < -0.022 ? 64.0 : 37.0);
    }

    // Moths, nearest first.
    for (int i = 0; i < MOTHS; i++) {
        float size = span(i);
        vec2 at = mem(i, 1).xy;
        vec2 q = uv - at;
        if (dot(q, q) > size * size * 1.45) continue;
        // Every other one passes behind the bulb.
        if (bulb.a > 32.5 && i % 2 == 1) break;
        float n = float(i);
        mat2 turn = rot(mem(i, 2).x);
        q = q * turn / size;
        float beat = sin(u_time * (17.0 + 9.0 * hash1(n + 11.0)) * p_frenzy + n * 2.0);
        float open = 0.72 + 0.28 * beat;
        vec2 fold = vec2(1.0, q.y < 0.0 ? -open : open);
        vec2 w = q / fold;
        // The near wing takes the light, the far one is in its own shade.
        vec2 to = normalize(lamp - at);
        float lit = min(light, 1.2) * (0.95 + 0.4 * dot(to, normalize(uv - at + 0.0001))) * (0.85 + 0.3 * open);
        vec3 pale = mix(p_dust, p_bulb, 0.3) * (0.8 + 0.3 * hash1(n + 14.0));

        if (length(vec2((q.x + 0.1) / 0.4, q.y / 0.115)) < 1.0) {
            return vec4(pale * lit * (q.x > 0.08 ? 1.3 : 0.8), q.x > 0.22 ? 79.0 : q.x > 0.02 ? 77.0 : fract(q.x * 7.0) < 0.5 ? 56.0 : 61.0);
        }
        // Feelers, and the outline: leading edge, then the hem.
        vec2 a0 = at + turn * (vec2(0.28, 0.05) * fold) * size;
        vec2 a1 = at + turn * (vec2(0.52, 0.24) * fold) * size;
        if (on_line(uv, a0, a1)) return vec4(pale * lit * 0.7, line_code(uv, a0, a1));
        vec2 root = at + turn * (ROOT * fold) * size;
        vec2 tip = at + turn * (TIP * fold) * size;
        vec2 heel = at + turn * (HEEL * fold) * size;
        if (on_line(uv, root, tip)) return vec4(pale * lit * 1.35, line_code(uv, root, tip));
        if (on_line(uv, tip, heel)) return vec4(pale * lit * 0.8, line_code(uv, tip, heel));

        float fore = min(min(side(w, ROOT, TIP), side(w, TIP, HEEL)), side(w, HEEL, vec2(-0.12, 0.0)));
        float hind = 1.0 - length((rot(0.5) * (w - vec2(-0.32, 0.34))) / vec2(0.27, 0.38));
        if (max(fore, hind) < 0.0) continue;
        // In front of the bulb a wing is a lampshade: amber, with the veins dark.
        if (bulb.a > 32.5) {
            float vein = abs(fract(atan(w.y, w.x + 0.3) * 4.0) - 0.5);
            return vec4(p_bulb * vec3(1.0, 0.66, 0.36) * hum * (vein < 0.12 ? 0.35 : 0.9), vein < 0.12 ? 124.0 : 37.0);
        }
        if (fore > 0.0) {
            // One ringed eye on each forewing, a pale band inside it, a dark hem outside.
            float eye = length((w - vec2(0.2, 0.62)) * vec2(1.0, 0.8));
            if (eye < 0.065) return vec4(p_bulb * lit * 1.3, 64.0);
            if (eye < 0.15) return vec4(pale * lit * 0.16, 46.0);
            float hem = side(w, TIP, HEEL);
            if (hem < 0.12) return vec4(pale * lit * 0.22, 58.0);
            float band = abs(w.y - 0.36 - 0.25 * w.x);
            return vec4(pale * lit * (band < 0.07 ? 1.25 : 0.72), band < 0.07 ? 56.0 : fract(w.y * 7.0 + w.x * 3.0) < 0.5 ? 37.0 : 115.0);
        }
        return vec4(pale * lit * (hind < 0.14 ? 0.8 : hind < 0.34 ? 0.25 : 0.62), hind < 0.14 ? 126.0 : hind < 0.34 ? 46.0 : fract(w.y * 6.0) < 0.5 ? 58.0 : 59.0);
    }
    if (bulb.a > 32.5) return bulb;

    vec2 hook = vec2(mix(lamp_home().x, lamp.x, 0.35), view().y + 0.05);
    vec2 cap = lamp + vec2(0.0, 0.16);
    if (uv.y > cap.y && on_line(uv, cap, hook)) return vec4(vec3(0.5, 0.46, 0.4) * (0.3 + min(light, 1.0) * 0.6), stroke(hook - cap));

    // Wing dust, sinking through the light.
    vec2 g = vec2(floor(uv.x / cs.x), 0.0);
    float lane = hash1(g.x + 0.5);
    float y = uv.y / cs.y + u_time * (1.6 + 2.6 * lane) + lane * 300.0;
    float grain = hash2(vec2(g.x, floor(y)));
    if (grain > 0.985) {
        float l = light * (0.5 + 0.5 * sin(u_time * (0.8 + lane) + grain * 700.0)) * 0.6;
        if (l > 0.05) return vec4(mix(p_dust, p_bulb, 0.5) * min(l, 0.8), l > 0.5 ? 43.0 : l > 0.2 ? 39.0 : 46.0);
    }
    return vec4(0.0, 0.0, 0.0, 32.0);
}
