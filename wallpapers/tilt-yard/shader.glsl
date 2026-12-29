// The seven tinctures. Even numbers are colours, odd ones metals or sable, and
// the rule holds: never colour on colour, never metal on metal.
vec3 colour(float k) {
    if (k < 1.0) return vec3(0.95, 0.09, 0.14);  // gules
    if (k < 2.0) return vec3(0.1, 0.27, 0.98);   // azure
    if (k < 3.0) return vec3(0.03, 0.62, 0.3);   // vert
    if (k < 4.0) return vec3(0.6, 0.13, 0.78);   // purpure
    return vec3(0.98, 0.4, 0.06);                // tenne
}
vec3 metal(float k) { return k < 0.58 ? vec3(1.0, 0.79, 0.12) : vec3(0.95, 0.95, 0.92); }

float cloth(vec2 uv) {
    vec2 g = (uv / view() + 1.0) * 32.0 - 0.5;
    vec2 i = floor(g);
    vec2 f = g - i;
    int x = int(clamp(i.x, 0.0, 62.0));
    int y = int(clamp(i.y, 0.0, 62.0));
    return mix(mix(mem(x, y).x, mem(x + 1, y).x, f.x), mix(mem(x, y + 1).x, mem(x + 1, y + 1).x, f.x), f.y);
}
// True where the second tincture goes: how the field is cut.
bool divided(vec2 p, float kind) {
    if (kind < 1.0) return p.x > 0.0;                                        // per pale
    if (kind < 2.0) return p.x * p.y > 0.0;                                  // quarterly
    if (kind < 3.0) return p.y > p.x * 1.4;                                  // per bend
    if (kind < 4.0) return mod(floor(p.y / 0.085), 2.0) > 0.5;               // barry
    if (kind < 5.0) return mod(floor(p.x / 0.066) + floor(p.y / 0.066), 2.0) > 0.5; // chequy
    if (kind < 6.0) return p.y + abs(p.x) * 0.9 < 0.0;                       // per chevron
    if (kind < 7.0) return mod(floor(p.x / 0.058 + 0.5), 2.0) > 0.5;         // paly
    if (kind < 8.0) return mod(floor((p.x + p.y) / 0.08), 2.0) > 0.5;        // bendy
    return false;                                                            // plain
}
bool charge(vec2 p, float kind) {
    float r = length(p);
    float a = atan(p.x, p.y);
    if (kind < 1.0) return min(abs(p.x), abs(p.y)) < 0.026 && max(abs(p.x), abs(p.y)) < 0.13;    // cross
    if (kind < 2.0) return abs(abs(p.x) - abs(p.y)) < 0.036 && r < 0.15;                          // saltire
    if (kind < 3.0) return r < 0.1 && length(p - vec2(0.0, 0.05)) > 0.085;                        // crescent
    if (kind < 4.0) {                                                                             // mullet
        float k = abs(mod(a + 0.628, 1.2566) - 0.6283);
        return r * (0.62 + 0.62 * k) < 0.072;
    }
    if (kind < 5.0) return abs(p.x) + abs(p.y) * 0.72 < 0.092 && abs(p.x) + abs(p.y) * 0.72 > 0.036; // mascle
    if (kind < 6.0) {                                                                             // tower
        bool keep = abs(p.x) < 0.062 && p.y > -0.11 && p.y < 0.05;
        bool head = abs(p.x) < 0.086 && p.y >= 0.05 && p.y < (fract(p.x / 0.0573 + 0.75) < 0.5 ? 0.125 : 0.085);
        bool door = abs(p.x) < 0.022 && p.y < -0.035;
        return (keep || head) && !door;
    }
    if (kind < 7.0) return r < 0.056 || (r < 0.125 && abs(fract(a / 0.7854) - 0.5) < 0.19);       // sun
    if (kind < 8.0) {                                                                             // three roundels
        vec2 q = vec2(abs(p.x), p.y);
        return length(q - vec2(0.062, 0.05)) < 0.042 || length(p - vec2(0.0, -0.066)) < 0.042;
    }
    // Sword, point up.
    return (abs(p.x) < 0.015 && p.y > -0.13 && p.y < 0.14) || (abs(p.x) < 0.06 && abs(p.y + 0.06) < 0.015);
}

vec4 cell(vec2 uv) {
    vec2 cs = cell_size();
    float w = 0.37 * p_banner;
    float drop = 0.56 * p_banner;
    float t = u_time;

    // Rows hang like tiles: the row above covers the head of the row below.
    float row = floor(uv.y / drop);
    for (int k = 1; k >= 0; k--) {
        float r = row + float(k);
        float rope = (r + 1.0) * drop;
        float shift = 0.5 * mod(r, 2.0);
        float sag = 0.014 * cos((uv.x / w + shift) * 6.2831853);
        float down = rope + sag - uv.y;
        if (k == 0 && down < cs.y * 0.9) return vec4(vec3(1.0, 0.86, 0.5) * p_sun, fract(uv.x / w + shift) < 0.06 ? 48.0 : 61.0);

        // Wind: slow swells across the yard, a flutter on top, looser towards the hem.
        float loose = smoothstep(0.0, drop * 1.2, down);
        float gust = 0.55 + 0.45 * sin(t * 0.37 - uv.x * 0.8 + r);
        float phase = uv.x * 5.0 - t * 2.1 + down * 5.5 + r * 1.7;
        float touch = cloth(uv);
        float sway = loose * p_wind * gust * (0.03 * sin(phase) + 0.011 * sin(phase * 2.3 + 1.0)) + touch * 0.045 * (0.35 + loose);
        vec2 q = vec2(uv.x + sway, down * (1.0 + 0.05 * loose * sin(phase * 0.8)));
        float col = floor(q.x / w + shift);
        float seed = col * 7.13 + r * 31.7 + floor(p_herald) * 101.0;
        vec2 p = vec2((fract(q.x / w + shift) - 0.5) * w, drop * 0.53 - q.y) / p_banner;
        float edge = 0.185 - abs(p.x);

        // Hems: square, pointed, swallow-tailed, or cut in three.
        float cut = hash1(seed + 1.0);
        float len = 0.32;
        if (cut < 0.3) len = 0.38 - 0.62 * abs(p.x);
        else if (cut < 0.62) len = 0.25 + 0.68 * abs(p.x);
        else if (cut < 0.82) len = 0.29 + 0.07 * step(0.5, fract(p.x / 0.123 + 0.25));
        if (-p.y > len || edge < 0.006) continue;

        bool on_metal = hash1(seed + 2.0) < 0.42;
        vec3 hue = colour(floor(hash1(seed + 3.0) * 5.0));
        vec3 other = colour(mod(floor(hash1(seed + 3.0) * 5.0) + 1.0 + floor(hash1(seed + 4.0) * 3.0), 5.0));
        vec3 shine = metal(hash1(seed + 5.0));
        float field = floor(hash1(seed + 6.0) * 11.0);
        bool half_two = divided(p, field);
        bool busy = field >= 3.0 && field < 5.0 || field >= 6.0 && field < 8.0;
        vec3 rgb = on_metal ? shine : hue;
        float code = on_metal ? 56.0 : 72.0;
        if (half_two) {
            rgb = busy ? (on_metal ? hue : shine) : (on_metal ? metal(1.0 - hash1(seed + 5.0)) : other);
            code = busy ? (on_metal ? 72.0 : 56.0) : 78.0;
        }
        if (charge(p - vec2(0.0, 0.02), floor(hash1(seed + 7.0) * 9.0)) && !(busy && hash1(seed + 8.0) < 0.5)) {
            rgb = busy ? vec3(0.1, 0.09, 0.13) : on_metal ? hue : shine;
            if (busy) rgb = mix(hue, vec3(1.0), 0.08) * 0.45;
            code = 64.0;
        }
        // Fringe and seam.
        if (len + p.y < 0.026) { rgb = shine; code = 87.0; }
        else if (edge < 0.017) { rgb = mix(rgb, shine, 0.75); code = 73.0; }

        // The sun is high on the left; folds turn towards it and away.
        float slope = loose * p_wind * gust * (cos(phase) + 0.8 * cos(phase * 2.3 + 1.0)) * 0.42;
        slope += (cloth(uv + vec2(0.04, 0.0)) - cloth(uv - vec2(0.04, 0.0))) * 0.8;
        float lit = clamp(0.88 + slope * 0.62, 0.28, 1.4) * p_sun;
        // Shadow of the row above.
        if (k == 0) lit *= 0.55 + 0.45 * smoothstep(0.02, 0.17, down);
        float weave = 0.94 + 0.12 * hash2(floor(uv / cs));
        if (lit > 1.12) code = 64.0;
        else if (lit < 0.5) code = 37.0;
        return vec4(rgb * lit * weave * 1.12 + max(lit - 1.05, 0.0) * 0.5, code);
    }
    // Sky between the tails.
    return vec4(vec3(0.32, 0.68, 1.0) * 0.75 * p_sun, 126.0);
}
