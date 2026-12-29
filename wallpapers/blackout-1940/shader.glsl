float gable(float f, float w) { return w * (1.0 - abs(f - 0.5) * 2.0); }

// Roof line of the street at x. Row 0 is the near side, row 1 the far one.
float roof(float x, float row) {
    float w = row < 0.5 ? 0.31 : 0.19;
    float id = floor(x / w + row * 0.4);
    float f = fract(x / w + row * 0.4);
    float r = hash2(vec2(id, row + 2.0));
    float h = (row < 0.5 ? -0.74 : -0.56) + 0.13 * hash2(vec2(id, row + 9.0));
    if (r < 0.45) h += gable(f, 0.085);
    else if (r < 0.6) h += step(0.5, f) * 0.05;
    else h += 0.012 * step(0.5, fract(f * 6.0));
    float stack = 0.12 + 0.7 * hash2(vec2(id, row + 4.0));
    if (r < 0.75 && abs(f - stack) < 0.05) h += 0.075;
    if (row > 0.5) {
        // Parish church, then the gasworks.
        float c = x + 0.98;
        if (abs(c) < 0.055) h = max(h, -0.12);
        if (abs(c) < 0.05) h = max(h, 0.2 - abs(c) * 6.4);
        float g = x - 1.12;
        if (abs(g) < 0.15) h = max(h, -0.34 + 0.02 * sqrt(max(0.0, 1.0 - g * g / 0.0225)));
        if (abs(x - 0.62) < 0.016) h = max(h, -0.1);
        if (abs(x - 0.71) < 0.016) h = max(h, -0.16);
    }
    return h;
}

vec4 cell(vec2 uv) {
    vec2 cs = cell_size();
    vec2 h = floor(uv / cs);

    // Low, broken cloud.
    float deck = smoothstep(0.16, 0.42, uv.y) * smoothstep(1.35, 0.75, uv.y);
    vec2 drift = vec2(uv.x * 2.1 - u_time * 0.025, uv.y * 5.6);
    float cover = smoothstep(0.66 - 0.32 * p_cloud, 0.84 - 0.26 * p_cloud, fbm(drift) + 0.3 * (fbm(drift * 3.3) - 0.4)) * deck;

    float beam = 0.0;
    float glow = 0.0;
    float above = 0.0;
    vec2 along = vec2(0.0, 1.0);
    for (int i = 0; i < BEAMS; i++) {
        float a = mem(i, 0).x;
        vec2 dir = vec2(sin(a), cos(a));
        vec2 p = uv - lamp(i);
        float s = dot(p, dir);
        float d = abs(dot(p, vec2(dir.y, -dir.x)));
        float w = 0.012 + 0.036 * s;
        // Past the cloud there is less of it left.
        float part = s > 0.0 ? smoothstep(w, w * 0.45, d) * exp(-s * 0.3) * mix(1.0, 0.45, smoothstep(0.5, 1.1, uv.y)) : 0.0;
        if (part > beam) { beam = part; along = dir; }
        vec2 spot = lamp(i) + dir * (1.18 / max(dir.y, 0.3));
        vec2 off = (uv - spot) * vec2(1.0, 1.4);
        glow += exp(-dot(off, off) * 9.0);
        above += 1.0 / (1.0 + 9.0 * (uv.x - spot.x) * (uv.x - spot.x));
    }

    // Rooftops. All they get is what the clouds hand back down.
    for (int r = 0; r < 2; r++) {
        float row = float(r);
        float top = roof(uv.x, row);
        if (uv.y > top) continue;
        float depth = top - uv.y;
        float sky = above * (row < 0.5 ? 0.1 : 0.16);
        bool tile = depth < cs.y;
        float slope = roof(uv.x + cs.x, row) - roof(uv.x - cs.x, row);
        if (tile) return vec4(p_arc * sky * 1.9, abs(slope) < 0.004 ? 95.0 : abs(slope) > cs.x * 3.0 ? 124.0 : slope > 0.0 ? 47.0 : 92.0);
        // Taped panes, one curtain not quite shut.
        vec2 g = vec2(uv.x / (row < 0.5 ? 0.085 : 0.06), depth / 0.1);
        vec2 id = floor(g);
        vec2 f = fract(g);
        bool pane = abs(f.x - 0.5) < 0.2 && abs(f.y - 0.62) < 0.2 && id.y < (row < 0.5 ? 4.0 : 3.0) && depth > 0.075;
        if (pane && r == 0) {
            float night = floor(u_time / 23.0);
            float when = mod(u_time, 23.0);
            float pick = floor(hash1(night) * 13.0) - 6.0;
            bool leak = p_chink && id.y == 1.0 && id.x == pick && abs(f.x - 0.5) < 0.09;
            if (leak && when > 9.0 && when < 13.0) return vec4(vec3(1.0, 0.72, 0.32) * 0.8, 124.0);
        }
        float seen = sky * exp(-depth * 3.2) * (row < 0.5 ? 0.9 : 0.6);
        float brick = hash2(vec2(floor(h.x / 4.0), h.y) + row * 7.0);
        return vec4(p_arc * seen, pane ? 120.0 : seen < 0.02 ? 32.0 : brick > 0.82 ? 61.0 : brick > 0.62 ? 46.0 : 32.0);
    }

    float shadow = 1.0;
    // Bombers, drawn from art.txt and lit only from below.
    for (int i = 0; i < PLANES; i++) {
        vec2 at = plane(i);
        if (abs(uv.x - at.x) > 0.13 || abs(uv.y - at.y) > 0.1) continue;
        bool big = i == 0 || i == 3 || i == 4 || i == 6;
        float c = big ? sprite(uv, at + vec2(-7.5, 3.5) * cs, 0, 0, 15, 7) : sprite(uv, at + vec2(-5.5, 2.5) * cs, 0, 7, 11, 5);
        // Keep the cloud off its outline, or bright on bright reads as nothing.
        if (c < 33.0) {
            vec2 near = (uv - at) / cs / (big ? vec2(9.0, 4.4) : vec2(7.0, 3.4));
            if (dot(near, near) < 1.0) shadow = 0.22;
            continue;
        }
        float lit = beam * (1.0 - 0.75 * cover);
        if (lit > 0.04) return vec4(mix(p_arc, vec3(1.0), 0.5) * min(0.35 + lit * 1.8, 1.0), c);
        // Unlit, it is a hole in the glow.
        return vec4(0.0, 0.0, 0.0, 32.0);
    }

    float grain = hash2(h);
    float lit = (beam * (0.3 + 1.2 * cover) + glow * cover * 0.32) * shadow;
    if (lit < 0.03) return vec4(0.0, 0.0, 0.0, 32.0);
    float code = 32.0;
    if (cover > 0.12) {
        float body = lit * (0.7 + 0.6 * noise(drift * 6.0));
        float left = fbm(drift + vec2(0.09, 0.0)) - fbm(drift - vec2(0.09, 0.0));
        code = body > 0.95 ? 64.0 : body > 0.66 ? 56.0 : body > 0.42 ? 38.0 : body > 0.22 ? (left > 0.0 ? 40.0 : 41.0) : body > 0.1 ? 126.0 : 46.0;
    } else {
        // Clean air shows a beam only by its dust.
        float dust = noise(vec2(dot(uv, vec2(along.y, -along.x)) * 90.0, dot(uv, along) * 5.0 - u_time * 0.25));
        code = grain > 0.86 ? 58.0 : dust > 0.34 ? stroke(along) : 46.0;
        lit *= 0.7 + 0.7 * dust;
    }
    return vec4(p_arc * min(lit * 1.1, 1.0), code);
}
