const float WATER = -0.74;

float gable(float f, float w) { return w * (1.0 - abs(f - 0.5) * 2.0); }

// Roof line of the street at x. Row 0 is the near bank, row 1 the town behind it.
float roof(float x, float row) {
    float w = row < 0.5 ? 0.27 : 0.19;
    float id = floor(x / w + row * 0.4);
    float f = fract(x / w + row * 0.4);
    float r = hash2(vec2(id, row + 2.0));
    float h = (row < 0.5 ? -0.7 : -0.53) + 0.1 * hash2(vec2(id, row + 9.0));
    if (r < 0.45) h += gable(f, 0.085);
    else if (r < 0.6) h += step(0.5, f) * 0.05;
    float stack = 0.12 + 0.7 * hash2(vec2(id, row + 4.0));
    if (r < 0.75 && abs(f - stack) < 0.05) h += 0.065;
    if (row > 0.5) {
        // A cathedral, two mill chimneys and the gasworks. They come round again on wide screens.
        x = mod(x + 1.9, 3.8) - 1.9;
        float c = abs(x + 0.86);
        if (c < 0.21) h = max(h, -0.36);
        if (c < 0.12) h = max(h, -0.28 + 0.16 * sqrt(1.0 - c * c / 0.0145));
        if (c < 0.016) h = max(h, 0.0);
        if (abs(c - 0.18) < 0.022) h = max(h, -0.2 - abs(c - 0.18) * 2.0);
        float g = x - 1.12;
        if (abs(g) < 0.15) h = max(h, -0.36);
        if (abs(x - 0.62) < 0.016) h = max(h, -0.1);
        if (abs(x - 0.71) < 0.016) h = max(h, -0.16);
    }
    return h;
}

vec4 cell(vec2 uv) {
    vec2 cs = cell_size();
    vec2 h = floor(uv / cs);
    // The river holds the sky upside down, pressed flat enough to reach the clouds.
    bool river = uv.y < WATER;
    float down = WATER - uv.y;
    float chop = noise(vec2(uv.x * 9.0 + u_time * 0.35, uv.y * 55.0 - u_time * 0.5));
    vec2 v = river ? vec2(uv.x + (chop - 0.5) * (0.03 + 0.16 * down), WATER + down * max(1.45 / (view().y + WATER), 1.0)) : uv;

    float beam = 0.0;
    float glow = 0.0;
    float above = 0.0;
    float wash = 0.0;
    vec2 along = vec2(0.0, 1.0);
    for (int i = 0; i < BEAMS; i++) {
        if (i >= beams()) break;
        float a = mem(i, 0).x;
        vec2 dir = vec2(sin(a), cos(a));
        vec2 p = v - lamp(i);
        float s = dot(p, dir);
        float d = abs(dot(p, vec2(dir.y, -dir.x)));
        float w = 0.012 + 0.036 * s;
        // Past the cloud there is less of it left.
        float part = s > 0.0 ? smoothstep(w, w * 0.45, d) * (exp(-s * 0.3) + 1.6 * exp(-s * 9.0)) * mix(1.0, 0.45, smoothstep(0.5, 1.1, v.y)) : 0.0;
        if (part > beam) { beam = part; along = dir; }
        vec2 spot = lamp(i) + dir * (1.18 / max(dir.y, 0.3));
        vec2 off = (v - spot) * vec2(1.0, 1.4);
        glow += exp(-dot(off, off) * 9.0);
        above += 1.0 / (1.0 + 9.0 * (v.x - spot.x) * (v.x - spot.x));
        wash += exp(-d * 6.0 - abs(s) * 2.0);
    }

    // Rooftops. All they get is what the clouds hand back down, and a beam that starts close by.
    for (int r = 0; r < 2; r++) {
        float row = float(r);
        float top = roof(v.x, row);
        if (v.y > top) continue;
        if (river) return vec4(0.0, 0.0, 0.0, 32.0);
        float depth = top - uv.y;
        float sky = above * (row < 0.5 ? 0.17 : 0.2) + wash * 0.5;
        float slope = roof(uv.x + cs.x, row) - roof(uv.x - cs.x, row);
        if (depth < cs.y) return vec4(p_arc * min(sky * 1.7, 0.9), abs(slope) < 0.004 ? 95.0 : abs(slope) > cs.x * 3.0 ? 124.0 : slope > 0.0 ? 47.0 : 92.0);
        // Taped panes, one curtain not quite shut.
        vec2 g = vec2(uv.x / (row < 0.5 ? 0.085 : 0.06), depth / 0.1);
        vec2 id = floor(g);
        vec2 f = fract(g);
        bool pane = abs(f.x - 0.5) < 0.2 && abs(f.y - 0.62) < 0.2 && id.y < 3.0 && depth > 0.075;
        if (pane && r == 0) {
            float night = floor(u_time / 23.0);
            float when = mod(u_time, 23.0);
            float pick = floor(hash1(night) * 13.0) - 6.0;
            bool leak = p_chink && id.y < 1.0 && id.x == pick && abs(f.x - 0.5) < 0.12;
            if (leak) {
                float open = smoothstep(9.0, 9.6, when) * smoothstep(13.0, 12.4, when);
                if (open > 0.02) return vec4(vec3(1.0, 0.72, 0.32) * open, 35.0);
            }
        }
        // Only some of the glass finds the light.
        float seen = pane && hash2(id + row * 9.0) > 0.5 ? sky * exp(-depth * 3.0) * 0.8 : 0.0;
        return vec4(p_arc * seen, seen < 0.03 ? 32.0 : 120.0);
    }

    float shadow = 1.0;
    if (!river) {
        // Bombers, drawn from art.txt and lit only from below.
        for (int i = 0; i < PLANES; i++) {
            vec2 at = plane(i);
            if (abs(uv.x - at.x) > 0.13 || abs(uv.y - at.y) > 0.1) continue;
            bool big = i == 0 || i == 3 || i == 4 || i == 6;
            float c = big ? sprite(uv, at + vec2(-7.5, 3.5) * cs, 0, 0, 15, 7) : sprite(uv, at + vec2(-5.5, 2.5) * cs, 0, 7, 11, 5);
            if (c < 33.0) {
                // Keep the cloud off its outline, or bright on bright reads as nothing.
                vec2 near = (uv - at) / cs / (big ? vec2(9.0, 4.4) : vec2(7.0, 3.4));
                if (dot(near, near) < 1.0) shadow = 0.22;
                continue;
            }
            // Unlit, it is a hole in the glow.
            return beam > 0.04 ? vec4(mix(p_arc, vec3(1.0), 0.5) * min(0.35 + beam * 1.5, 1.0), c) : vec4(0.0, 0.0, 0.0, 32.0);
        }
        // Barrage balloons ride on their cables, below the cloud.
        float k = floor(uv.x / 1.05);
        vec2 at = vec2((k + 0.3 + 0.4 * hash1(k + 40.0)) * 1.05, -0.02 + 0.16 * hash1(k + 50.0));
        at += vec2(0.02 * sin(u_time * 0.23 + k), 0.012 * sin(u_time * 0.31 + k * 2.0));
        float c = sprite(uv, at + vec2(-10.0, 3.0) * cs, 0, 12, 20, 7);
        float lit = 0.16 + min(above * 0.05, 0.2) + beam * 1.4;
        if (c == 35.0) return vec4(p_arc * lit * 0.45, beam > 0.1 ? 58.0 : 32.0);
        if (c > 32.0) return vec4(p_arc * min(lit, 1.0), c);
        vec2 foot = at + vec2(0.0, -3.5) * cs;
        if (uv.y < foot.y && on_line(uv, foot, vec2(at.x + 0.06, -0.6))) return vec4(p_arc * lit * 0.6, 124.0);

        // Flak a long way off: opens, glows, and takes seconds to go.
        for (int i = 0; i < 4; i++) {
            float n = float(i);
            float clock = u_time / 8.5 + n * 0.27;
            float age = fract(clock) * 8.5;
            float id = floor(clock) + n * 17.0;
            vec2 q = uv - vec2((hash1(id) * 2.0 - 1.0) * view().x, -0.12 + 0.3 * hash1(id + 0.5));
            float r = length(q * vec2(1.0, 1.25)) / ((0.022 + 0.055 * (1.0 - exp(-age * 1.3))) * (0.7 + 0.6 * noise(q * 45.0 + id)));
            if (r > 1.0) continue;
            float hot = smoothstep(0.0, 0.4, age) * exp(-age * 0.75) * (1.25 - r) * (0.6 + 0.8 * noise(q * 60.0 + id));
            if (hot > 0.05) return vec4(mix(vec3(0.85, 0.36, 0.16), vec3(1.0, 0.82, 0.55), min(hot, 1.0)) * min(hot * 1.3, 1.0), hot > 0.6 ? 64.0 : hot > 0.35 ? 37.0 : hot > 0.16 ? 111.0 : q.x < 0.0 ? 40.0 : 41.0);
        }
    }

    // Low, broken cloud. Nobody sees it where no light gets to.
    float cover = 0.0;
    vec2 drift = vec2(v.x * 2.1 - u_time * 0.025, v.y * 5.6);
    if (beam + glow > 0.03) {
        float deck = smoothstep(0.16, 0.42, v.y) * smoothstep(1.35, 0.75, v.y);
        if (deck > 0.0) cover = smoothstep(0.66 - 0.32 * p_cloud, 0.84 - 0.26 * p_cloud, fbm(drift) + 0.3 * (fbm(drift * 3.3) - 0.4)) * deck;
    }
    float lit = (beam * (0.3 + 1.2 * cover) + glow * cover * 0.32) * shadow;
    if (river) {
        // Broken into strokes by the chop, longer towards us.
        lit = min(lit * 1.1, 0.9) * smoothstep(0.62, 0.3, chop - lit * 0.4);
        if (lit < 0.04) return vec4(0.0, 0.0, 0.0, 32.0);
        return vec4(p_arc * lit, lit > 0.5 ? 61.0 : lit > 0.2 ? 126.0 : 45.0);
    }
    if (lit < 0.03) return vec4(0.0, 0.0, 0.0, 32.0);
    float code = 32.0;
    if (cover > 0.12) {
        float body = lit * (0.7 + 0.6 * noise(drift * 6.0));
        float left = fbm(drift + vec2(0.09, 0.0)) - fbm(drift - vec2(0.09, 0.0));
        code = body > 0.95 ? 64.0 : body > 0.66 ? 56.0 : body > 0.42 ? 38.0 : body > 0.22 ? (left > 0.0 ? 40.0 : 41.0) : body > 0.1 ? 126.0 : 46.0;
    } else {
        // Clean air shows a beam only by its dust.
        float dust = noise(vec2(dot(uv, vec2(along.y, -along.x)) * 90.0, dot(uv, along) * 5.0 - u_time * 0.25));
        code = hash2(h) > 0.86 ? 58.0 : dust > 0.34 ? stroke(along) : 46.0;
        lit *= 0.7 + 0.7 * dust;
    }
    return vec4(p_arc * min(lit * 1.1, 1.0), code);
}
