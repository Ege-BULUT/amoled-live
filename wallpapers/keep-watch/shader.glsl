// x: battlement height. y: on a round tower, how far across it we are (-1 to 1).
// z: 1 on the rim of an arch.
float crenel(float x, float size) { return step(0.5, fract(x / size)) * 0.05; }
void tower(inout vec3 w, vec2 p, float c, float half_width, float top, float size) {
    // The fighting deck stands out a little over the shaft.
    float n = (p.x - c) / (half_width + (p.y > top - 0.06 ? 0.016 : 0.0));
    if (abs(n) < 1.0 && top > w.x) w = vec3(top + crenel(p.x - c + 0.02, size), n, 0.0);
}
vec3 wall(vec2 p) {
    float x = p.x;
    vec3 w = vec3(0.02 + 0.05 * step(0.0, x) + crenel(x, 0.09), 0.0, 0.0);
    if (x < -1.5) {
        // West of the last tower nobody has repaired it.
        float gone = (-1.5 - x) / 1.7;
        w.x = -0.04 - 0.42 * gone + 0.2 * (noise(vec2(floor(x * 11.0) * 0.45, 3.0)) - 0.5) * step(x, -1.55);
        if (gone > 1.0) w.x = -9.0;
    }
    if (x > 1.5) {
        // East of it the causeway runs out over the water.
        float bay = (fract((x - 1.5) / 0.48) - 0.5) * 0.48;
        float hole = p.y < -0.38 ? 0.185 - abs(bay) : 0.185 - length(vec2(bay, p.y + 0.38));
        w = vec3(x > 4.5 || hole > 0.0 ? -9.0 : -0.13, 0.0, step(-0.02, hole));
        tower(w, p, 4.42, 0.13, 0.16, 0.07);
    }
    tower(w, p, -1.3, 0.17, 0.42, 0.075);
    tower(w, p, -0.62, 0.12, 0.3, 0.068);
    tower(w, p, 0.08, 0.27, 0.62, 0.082);
    tower(w, p, 0.19, 0.075, 0.74, 0.05);
    tower(w, p, 0.78, 0.13, 0.36, 0.072);
    tower(w, p, 1.36, 0.15, 0.5, 0.078);
    return w;
}
// The guard's round: along the walls and over every tower, there and back.
float round_trip() { return fract(u_time * 0.011 * p_walk); }
vec2 guard() {
    float x = mix(-1.44, 1.45, abs(round_trip() * 2.0 - 1.0));
    float y = 0.0;
    for (int i = -3; i <= 3; i++) y += wall(vec2(x + float(i) * 0.012, 2.0)).x / 7.0;
    return vec2(x, y + 0.03);
}
float ground(float x) {
    return -0.46 + (0.05 * sin(x * 2.1 + 0.6) + 0.025 * sin(x * 7.0)) * smoothstep(1.9, 1.5, x) - 0.05 * smoothstep(1.5, 1.9, x);
}
float hills(float x) { return -0.3 + 0.62 * noise(vec2(x * 0.8 + 3.0, 7.0)) + 0.1 * noise(vec2(x * 3.1, 2.0)); }

const vec4 NOTHING = vec4(0.0, 0.0, 0.0, 32.0);

vec4 stone(vec2 p, vec2 lamp, vec3 w) {
    vec2 cs = cell_size();
    float base = ground(p.x);
    vec2 to = lamp - p;
    float lit = (0.88 + 0.12 * noise(vec2(u_time * 5.0, 0.0))) * 2.8 * exp(-length(to * vec2(1.0, 1.1)) * 4.8 / p_reach);
    // Round towers turn one side to the lamp and keep the other for themselves.
    lit *= clamp(0.72 + 0.7 * w.y * clamp(to.x / 0.25, -1.0, 1.0) - 0.35 * w.y * w.y, 0.04, 1.3);

    // Window slits, two characters by three. Some are always awake, others only while he is near.
    vec2 grid = vec2(0.115, 0.17);
    vec2 pane = floor((p + vec2(0.0, 0.3)) / grid);
    vec2 k = floor(p / cs) - floor(((pane + 0.5) * grid - vec2(0.0, 0.3)) / cs);
    vec2 gate = vec2(p.x - 0.08, p.y - base);
    if ((k.x == 0.0 || k.x == 1.0) && abs(k.y) < 1.5 && w.x - p.y > 0.1 && hash2(pane + 4.0) > 0.76 && abs(gate.x) > 0.16 && (abs(p.x) < 1.5 || p.x > 4.2)) {
        float home = hash2(pane + 9.0);
        float on = home > 0.55 ? 0.8 + 0.2 * sin(u_time * (0.7 + home) + home * 40.0) : 0.0;
        on = max(on, smoothstep(0.4, 0.05, abs((pane.x + 0.5) * 0.115 - lamp.x)));
        if (on > 0.05) return vec4(mix(p_lantern, vec3(1.0, 0.9, 0.7), k.y < 0.5 ? 0.35 : 0.0) * on * (k.y > 0.5 ? 0.6 : 1.0), k.y > 0.5 ? 94.0 : 35.0);
        return NOTHING;
    }
    // Gate with a portcullis, and embers of a guardroom fire behind it.
    float arch = 0.2 + 0.09 * sqrt(max(0.0, 1.0 - gate.x * gate.x / 0.011));
    if (abs(gate.x) < 0.105 && gate.y < arch) {
        bool bar = mod(floor(p.x / cs.x), 3.0) < 0.5 || mod(floor(p.y / cs.y), 3.0) < 0.5;
        float ember = 0.5 * exp(-gate.y * 9.0) * (0.8 + 0.2 * noise(vec2(u_time * 2.0, 8.0)));
        return vec4(p_lantern * (0.07 + ember + lit), bar ? 43.0 : 32.0);
    }
    // Coursed masonry. A block shows its face only when the lamp is close; further off
    // there are joints, and in the dark not even all of those.
    float row = floor(p.y / cs.y);
    float col = floor(p.x / cs.x);
    float course = floor(row / 2.0);
    float shift = floor(hash1(course) * 7.0);
    float block = hash2(vec2(floor((col + shift) / 7.0), course));
    bool bed = mod(row, 2.0) < 0.5;
    float face = lit * (0.45 + 0.9 * block);
    float code = face < 0.1 ? 32.0 : face < 0.2 ? 46.0 : face < 0.36 ? 58.0 : face < 0.6 ? 61.0 : 37.0;
    if (bed) {
        code = mod(col + shift, 7.0) < 0.5 ? 124.0 : 95.0;
        face = lit * 0.75;
        if (block > 0.45 + lit * 5.0) code = 32.0;
    }
    // A cold sky picks out the battlements and the west side of every tower.
    float sky = 0.07 + 0.2 * smoothstep(-0.55, -1.0, w.y);
    face = 1.0 - exp(-face * 1.3);
    if (p.y + cs.y > w.x || w.z > 0.5) {
        code = 35.0;
        sky = 0.3;
        face = 1.0 - exp(-lit * 2.0);
    } else if (w.y < 0.0 && sky > 0.2 && code == 32.0) {
        code = 58.0;
    }
    vec3 rgb = p_stone * vec3(0.68, 0.84, 1.08) * sky + (p_stone * 0.5 + 0.5) * mix(p_lantern, vec3(1.0, 0.88, 0.62), face * face * 0.6) * face * 1.15;
    return vec4(rgb, code);
}

// What stands behind the castle: hills in outline, a farm still awake, a few stars.
vec4 far(vec2 p) {
    vec2 cs = cell_size();
    vec2 id = floor(p / cs);
    vec3 cold = p_stone * vec3(0.68, 0.86, 1.1);
    float x = (id.x + 0.5) * cs.x;
    vec2 a = vec2(x - cs.x, hills(x - cs.x));
    vec2 b = vec2(x + cs.x, hills(x + cs.x));
    if (on_line(p, a, b)) return vec4(cold * 0.24, line_code(p, a, b));
    if (p.y < b.y) {
        vec2 farm = id - floor(vec2(p.x < 0.0 ? -3.72 : 3.3, p.x < 0.0 ? -0.12 : -0.02) / cs);
        if (farm.y == 0.0 && (farm.x == 0.0 || farm.x == 1.0 || farm.x == 5.0)) return vec4(p_lantern * (0.6 + 0.25 * sin(u_time * 0.8 + farm.x)), 34.0);
        float mist = noise(vec2(p.x * 2.0 - u_time * 0.02, p.y * 9.0)) - (b.y - p.y) * 2.4;
        return mist > 0.42 ? vec4(cold * 0.16, 46.0) : NOTHING;
    }
    float star = hash2(id + 71.0);
    if (star > 0.9945) return vec4((cold + 0.12) * (0.3 + 0.7 * hash1(star * 91.0)) * (0.75 + 0.25 * sin(u_time * 0.7 + star * 5000.0)), star > 0.9988 ? 43.0 : star > 0.997 ? 42.0 : 46.0);
    return NOTHING;
}

vec4 cell(vec2 uv) {
    vec2 cs = cell_size();
    // On a phone the camera follows him, because the castle is wider than the screen.
    vec2 who = guard();
    // It moves by whole characters, or the masonry would crawl.
    vec2 p = uv + cs * 0.01;
    float wide = view().x;
    if (wide < 1.5) p.x += floor(clamp(who.x, -1.5 + wide, 1.5 - wide) / cs.x) * cs.x;

    // The man himself, and the lantern he holds out in front of him.
    float way = round_trip() < 0.5 ? -1.0 : 1.0;
    vec2 m = (floor(p / cs) - floor(who / cs)) * vec2(way, 1.0);
    vec2 lamp = who + vec2(way * 4.0, 3.0) * cs;
    float gait = sin(u_time * 7.0 * p_walk);
    if (abs(m.x - 4.0) < 1.5 && m.y >= 2.0 && m.y <= 4.0) {
        if (m.y == 3.0) return vec4(1.0, 0.95, 0.8, m.x == 4.0 ? 64.0 : 35.0);
        if (m.y == 2.0) return vec4(mix(p_lantern, vec3(1.0, 0.9, 0.7), 0.5), m.x == 4.0 ? 35.0 : 34.0);
        if (m.x == 4.0) return vec4(mix(p_lantern, vec3(1.0, 0.9, 0.7), 0.5), 94.0);
    }
    if (m.y == 4.0 && (m.x == 1.0 || m.x == 2.0)) return vec4(p_lantern * 0.8, 45.0);
    if (m.x == 0.0 && m.y == 5.0) return vec4(p_lantern, 79.0);
    if (m.x == 0.0 && (m.y == 4.0 || m.y == 3.0)) return vec4(p_lantern * 0.85, m.y > 3.5 ? 72.0 : 73.0);
    if (m.x == 0.0 && m.y == 2.0) return vec4(p_lantern * 0.6, gait > 0.0 ? 65.0 : 124.0);
    if (m.x == -2.0 && m.y >= 2.0 && m.y <= 8.0) return vec4(p_lantern * (0.5 - 0.03 * m.y), m.y == 8.0 ? 94.0 : 124.0);

    float shore = ground(p.x);
    vec3 w = wall(p);
    // Reeds, where nobody walks. They grow out of the shallows in front of everything.
    float reed = floor(p.x / cs.x);
    float bank = max(smoothstep(-2.6, -4.2, p.x), smoothstep(4.5, 5.3, p.x)) * noise(vec2(p.x * 1.9, 4.0));
    float tip = -0.98 + bank * (0.35 + 0.75 * hash1(reed));
    if (bank > 0.03 && p.y < tip && hash1(reed + 0.5) < 0.42) {
        float sway = sin(u_time * 0.6 + p.x * 1.4) + sin(u_time * 0.23 + reed);
        bool head = p.y > tip - cs.y * 2.5 && hash1(reed + 0.7) > 0.6;
        return vec4(p_stone * vec3(0.6, 0.82, 0.86) * (head ? 0.42 : 0.1 + 0.2 * smoothstep(0.5, 0.0, tip - p.y)), head ? 48.0 : sway > 0.9 ? 47.0 : sway < -0.9 ? 92.0 : 124.0);
    }
    if (p.y > shore) {
        if (p.y < w.x) return stone(p, lamp, w);
        // Damp air: the lamp is a little larger than itself.
        float haze = exp(-length((p - lamp) * vec2(1.0, 1.1)) * 11.0) * (0.1 + 1.3 * noise(p * vec2(9.0, 16.0) - vec2(u_time * 0.25, 0.0)));
        if (haze > 0.1 + 0.45 * hash2(floor(p / cs))) return vec4(p_lantern * haze * 0.75, haze > 0.5 ? 58.0 : 46.0);
        return far(p);
    }

    // The moat gives it all back, broken up.
    float depth = shore - p.y;
    float wave = sin(p.y * 90.0 + u_time * 1.6) * 0.012 + (noise(vec2(p.x * 9.0, p.y * 40.0 - u_time * 0.8)) - 0.5) * 0.05;
    vec2 r = vec2(p.x + wave * (0.5 + depth * 3.0), shore + depth * 1.1);
    w = wall(r);
    vec4 up = r.y < w.x ? stone(r, lamp, w) : NOTHING;
    float glow = exp(-abs(p.x - lamp.x + wave * 5.0) * (15.0 - 6.0 * min(depth, 1.0))) * exp(-depth * 0.9);
    float dash = noise(vec2(p.x * 7.0, floor(p.y / cs.y) * 3.1 + floor(u_time * 1.3)));
    vec3 rgb = up.rgb * (up.a == 32.0 ? 0.0 : 0.7) * exp(-depth * 1.5) + mix(p_lantern, vec3(1.0, 0.9, 0.7), glow * 0.5) * glow * 1.25 * smoothstep(0.3, 0.5, dash);
    // What little the sky gives lies in long broken lines, brighter towards the far bank.
    rgb += p_stone * vec3(0.68, 0.86, 1.1) * smoothstep(0.66, 0.9, dash) * 0.3 * exp(-depth * 2.0);
    if (max(rgb.r, max(rgb.g, rgb.b)) < 0.05) return NOTHING;
    return vec4(rgb, dash > 0.55 ? 126.0 : 45.0);
}
