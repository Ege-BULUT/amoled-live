// Battlement height at x. Towers are listed left to right.
float tower(float x, float c, float w, float top) { return abs(x - c) < w ? top : -9.0; }
float crenel(float x, float size) { return step(0.5, fract(x / size)) * 0.05; }
float wall_top(float x) {
    float h = 0.02 + 0.05 * step(0.0, x) + crenel(x, 0.09);
    if (abs(x) > 1.52) h = -9.0;
    h = max(h, tower(x, -1.3, 0.17, 0.42) + crenel(x + 0.01, 0.075));
    h = max(h, tower(x, -0.62, 0.12, 0.3) + crenel(x, 0.068));
    h = max(h, tower(x, 0.08, 0.27, 0.62) + crenel(x + 0.02, 0.082));
    h = max(h, tower(x, 0.19, 0.075, 0.74) + crenel(x, 0.05));
    h = max(h, tower(x, 0.78, 0.13, 0.36) + crenel(x + 0.03, 0.072));
    h = max(h, tower(x, 1.36, 0.15, 0.5) + crenel(x, 0.078));
    return h;
}
// The guard's round: along the walls and over every tower, there and back.
vec2 guard() {
    float t = abs(fract(u_time * 0.011 * p_walk) * 2.0 - 1.0);
    float x = mix(-1.46, 1.47, t);
    float y = 0.0;
    for (int i = -3; i <= 3; i++) y += wall_top(x + float(i) * 0.012) / 7.0;
    return vec2(x, max(y, -0.05) + 0.03);
}
float ground(float x) { return -0.46 + 0.05 * sin(x * 2.1 + 0.6) + 0.025 * sin(x * 7.0); }

vec4 stone(vec2 p, vec2 who) {
    vec2 cs = cell_size();
    float top = wall_top(p.x);
    float base = ground(p.x);
    float d = length((p - who) * vec2(1.0, 1.15));
    float flick = 0.88 + 0.12 * noise(vec2(u_time * 8.0, 0.0));
    float lit = flick * exp(-d * 3.1 / p_reach);
    if (p.y > top || p.y < base) return vec4(0.0, 0.0, 0.0, 32.0);

    // Window slits. Each one stays lit for a while after he has passed.
    vec2 g = vec2(p.x / 0.115, (p.y + 0.3) / 0.17);
    vec2 id = floor(g);
    vec2 f = fract(g);
    bool slit = abs(f.x - 0.5) < 0.1 && abs(f.y - 0.5) < 0.2 && top - p.y > 0.1 && hash2(id + 4.0) > 0.7;
    if (slit) {
        float home = hash2(id + 9.0);
        float on = home > 0.6 ? 0.55 + 0.25 * sin(u_time * (2.0 + home * 3.0) + home * 40.0) : 0.0;
        on = max(on, smoothstep(0.35, 0.0, abs((id.x + 0.5) * 0.115 - who.x)) * 0.9);
        return vec4(p_lantern * (on + 0.02), on > 0.05 ? 35.0 : 32.0);
    }
    // Gate with a portcullis.
    vec2 gate = vec2(p.x - 0.08, p.y - base);
    if (abs(gate.x) < 0.105 && gate.y < 0.2 + 0.09 * sqrt(max(0.0, 1.0 - gate.x * gate.x / 0.011))) {
        bool bar = mod(floor(p.x / cs.x), 3.0) < 0.5 || mod(floor(p.y / cs.y), 3.0) < 0.5;
        return vec4(p_lantern * (0.1 + lit), bar ? 43.0 : 32.0);
    }
    // Coursed masonry: joints every third row, offset per course, a few missing.
    float row = floor(p.y / cs.y);
    float col = floor(p.x / cs.x);
    float course = floor(row / 2.0);
    float shift = floor(hash1(course) * 7.0);
    float code = 32.0;
    if (mod(row, 2.0) < 0.5) code = 95.0;
    if (mod(col + shift, 7.0) < 0.5 && mod(row, 2.0) < 0.5) code = 124.0;
    float block = hash2(vec2(floor((col + shift) / 7.0), course));
    if (code == 32.0 && block > 0.72) code = block > 0.9 ? 58.0 : 46.0;
    // The top edge catches the light first.
    bool edge = p.y + cs.y > top;
    if (edge) code = 35.0;
    float faint = edge ? 0.34 : 0.1;
    vec3 rgb = p_stone * faint + (p_stone * 0.55 + 0.45) * p_lantern * lit * (edge ? 1.7 : 1.1 + 0.5 * block);
    return vec4(rgb, code);
}

vec4 cell(vec2 uv) {
    vec2 cs = cell_size();
    // On a phone the camera follows him, because the castle is wider than the screen.
    vec2 who = guard();
    vec2 p = uv;
    float wide = view().x;
    if (wide < 1.5) p.x += clamp(who.x, -1.5 + wide, 1.5 - wide);

    // The man himself: three characters of him, and the lantern he holds out.
    vec2 m = floor((p - who) / cs + 0.5);
    float way = fract(u_time * 0.011 * p_walk) < 0.5 ? -1.0 : 1.0;
    float gait = sin(u_time * 7.0 * p_walk);
    if (m.x == way * 2.0 && m.y == 2.0) return vec4(vec3(1.0, 0.94, 0.8), 42.0);
    if (m.x == way && m.y == 2.0) return vec4(p_lantern * 0.8, 45.0);
    if (m.x == 0.0 && m.y == 3.0) return vec4(p_lantern, 111.0);
    if (m.x == 0.0 && m.y == 2.0) return vec4(p_lantern * 0.85, 72.0);
    if (m.x == 0.0 && m.y == 1.0) return vec4(p_lantern * 0.7, gait > 0.0 ? 65.0 : 124.0);
    if (m.x == -way && m.y >= 1.0 && m.y <= 5.0) return vec4(p_lantern * 0.5, m.y == 5.0 ? 94.0 : 124.0);

    float shore = ground(p.x);
    if (p.y > shore) return stone(p, who);

    // The moat gives it all back, broken up.
    float depth = shore - p.y;
    float wave = sin(p.y * 90.0 + u_time * 1.6) * 0.012 + (noise(vec2(p.x * 9.0, p.y * 40.0 - u_time * 0.8)) - 0.5) * 0.05;
    vec2 r = vec2(p.x + wave * (0.5 + depth * 3.0), shore + depth * 1.1);
    vec4 up = stone(r, who);
    float glow = exp(-abs(p.x - who.x + wave * 4.0) * 16.0) * exp(-depth * 1.7);
    float dash = noise(vec2(p.x * 7.0, floor(p.y / cs.y) * 3.1 + floor(u_time * 1.3)));
    vec3 rgb = up.rgb * 0.7 * exp(-depth * 1.5) + p_lantern * glow * 0.8 * step(0.42, dash);
    if (max(rgb.r, max(rgb.g, rgb.b)) < 0.03) return vec4(0.0, 0.0, 0.0, 32.0);
    return vec4(rgb, dash > 0.55 ? 126.0 : 45.0);
}
