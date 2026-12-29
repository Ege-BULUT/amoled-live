bool seg(vec2 p, vec2 a, vec2 b) { float k = world(); return on_line(p / k, a / k, b / k); }
float seg_code(vec2 p, vec2 a, vec2 b) { float k = world(); return line_code(p / k, a / k, b / k); }

vec4 cell(vec2 uv) {
    vec2 p = to_world(uv);
    vec2 cs = cell_size() * world();
    vec2 id = floor(p / cs);
    vec3 warm = mix(p_fire, vec3(1.0, 0.8, 0.55), 0.35); // firelight once it lands on something
    float flick = 0.85 + 0.3 * (noise(vec2(u_time * 9.0, 3.0)) - 0.5);

    // Every burning pot is a lamp. Nothing else shines.
    float light = 0.0;
    for (int i = 0; i < SHOTS; i++) {
        vec4 shot = mem(i, 1);
        if (shot.z > 13.0) continue;
        float d = length(p - pot_at(shot) - vec2(0.0, 0.05));
        light += burn(shot.z) * exp(-d * 2.1 / p_reach) * 1.5;
    }
    light *= flick;

    // Pots, their tails, and what they leave burning.
    for (int i = 0; i < SHOTS; i++) {
        vec4 shot = mem(i, 1);
        if (shot.z > 13.0) continue;
        vec2 at = pot_at(shot);
        float after = shot.z - SWING - FLIGHT;
        vec2 c = floor(at / cs);
        if (after < 0.0) {
            vec2 k = id - c;
            if (k.y == 0.0 && abs(k.x) < 1.5) return vec4(vec3(1.0, 0.95, 0.8), k.x == 0.0 ? 79.0 : 64.0);
            if (shot.z > SWING) {
                vec2 a = arm_tip(shot.w, SWING);
                float now = (shot.z - SWING) / FLIGHT;
                float s = (p.x - a.x) / (shot.x - a.x);
                float old = now - s;
                if (old > 0.0 && s > 0.0 && old < 0.42) {
                    vec4 then = vec4(shot.xy, SWING + s * FLIGHT, shot.w);
                    float sink = pot_at(then).y - 0.18 * old + 0.02 * sin(old * 60.0 + u_time * 12.0) * old * 4.0;
                    float wide = cs.y * 0.7 + 0.16 * old;
                    float off = abs(p.y - sink) / wide;
                    float spark = hash2(id + floor(u_time * 9.0) * vec2(3.0, 7.0));
                    float heat = (1.0 - off) * exp(-old * 8.0);
                    if (off < 1.0 && spark < 0.15 + heat * 1.3) {
                        vec3 hot = mix(p_fire * vec3(1.0, 0.55, 0.4), vec3(1.0, 0.9, 0.62), heat);
                        return vec4(hot * (0.25 + heat * 1.1), heat > 0.55 ? 42.0 : heat > 0.25 ? 34.0 : heat > 0.1 ? 39.0 : 46.0);
                    }
                }
            }
        } else {
            float power = burn(shot.z);
            vec2 f = (p - at) / vec2(0.07 + 0.05 * power, 0.13 * power + 0.03);
            float lick = noise(vec2(p.x * 26.0, p.y * 12.0 - u_time * 3.6)) * 0.9;
            float body = 1.0 - abs(f.x) - max(f.y, -f.y * 5.0) * 0.8 + lick - 0.35;
            if (body > 0.0 && power > 0.05) {
                vec3 hot = mix(p_fire, vec3(1.0, 0.93, 0.7), clamp(body * 1.1 - f.y * 0.4, 0.0, 1.0));
                return vec4(hot * min(1.0, 0.4 + power), body > 0.7 ? 38.0 : lick > 0.45 ? 40.0 : lick > 0.25 ? 41.0 : 94.0);
            }
        }
    }

    vec3 wood = vec3(0.86, 0.58, 0.36);
    float ground = land(p.x);

    // The engines: trestle, beam, sling side and a box of stones.
    for (int e = 0; e < 2; e++) {
        float i = float(e);
        float age = mem(1 + e, 0).x;
        vec2 o = pivot(i);
        if (abs(p.x - o.x) > 0.5) continue;
        float g = land(o.x);
        float a = arm_angle(age);
        vec2 dir = vec2(cos(a), sin(a));
        vec2 tip = o + 0.42 * dir;
        vec2 butt = o - 0.14 * dir;
        vec2 box = butt - vec2(0.0, 0.07);
        float l = 0.42 + light * 1.3;
        vec2 b = abs(p - box);
        if (b.x < 0.052 && b.y < 0.05) return vec4(wood * warm * l * 1.1 + 0.02, b.x > 0.036 ? 124.0 : 35.0);
        if (seg(p, tip, butt)) return vec4(wood * (warm * l * 1.5 + 0.03), seg_code(p, tip, butt));
        vec2 left = vec2(o.x - 0.17, g);
        vec2 right = vec2(o.x + 0.17, g);
        if (seg(p, left, o) || seg(p, right, o)) return vec4(wood * (warm * l + 0.03), p.x < o.x ? 47.0 : 92.0);
        if (seg(p, left + vec2(-0.06, 0.02), right + vec2(0.06, 0.02))) return vec4(wood * (warm * l + 0.03), 61.0);
        if (seg(p, mix(left, o, 0.45), mix(right, o, 0.45))) return vec4(wood * (warm * l + 0.02), 45.0);
    }

    // The army: shields up, pikes behind, shuffling where they stand.
    if (p.x < 0.62 && p.y < ground + 0.17) {
        float gap = 7.0;
        float who = floor(id.x / gap);
        float col = id.x - who * gap - floor(hash1(who) * 3.0);
        float base = floor(land((who + 0.5) * gap * cs.x) / cs.y);
        float step_up = hash1(who + floor(u_time * 1.7 + hash1(who) * 5.0)) > 0.85 ? 1.0 : 0.0;
        float row = id.y - base - step_up;
        float x = (who + 0.5) * gap * cs.x;
        bool clear = abs(x - ENGINES.x) > 0.24 && abs(x - ENGINES.y) > 0.24;
        if (clear && hash1(who + 30.0) > 0.22 && row >= 0.0 && row < 7.0) {
            float code = 32.0;
            if (col == 1.0) code = row == 0.0 ? 65.0 : row == 1.0 ? 72.0 : row == 2.0 ? 111.0 : 32.0;
            if (col == 2.0) code = row == 1.0 ? 41.0 : row == 0.0 ? 41.0 : 32.0;
            if (col == 0.0 && row >= 1.0) code = row == 6.0 ? 94.0 : 124.0;
            if (code != 32.0) return vec4((p_stone * 0.5 + 0.5) * warm * (0.36 + light * 1.3) + 0.02, code);
        }
    }

    // The wall. Long ashlars in brackets, loops for archers, men between the merlons.
    float top = rampart(p.x);
    if (p.y < top && p.y > ground) {
        float course = floor(id.y / 2.0);
        float lower = mod(id.y, 2.0);
        float joint = mod(id.x + floor(hash1(course) * 9.0), 9.0);
        float code = lower < 0.5 ? 95.0 : 32.0;
        if (joint == 0.0) code = 91.0;
        if (joint == 8.0) code = 93.0;
        float tone = 0.75 + 0.5 * hash2(vec2(floor((id.x + floor(hash1(course) * 9.0)) / 9.0), course));
        if (p.y > top - cs.y) { code = 77.0; tone = 1.5; }
        bool loop_hole = mod(id.x, 17.0) == 5.0 && mod(id.y, 11.0) > 7.0 && p.y < top - 0.12;
        if (loop_hole) return vec4(0.0, 0.0, 0.0, 32.0);
        // Close to a fire even the faces of the blocks show.
        if (code == 32.0 && light * tone > 0.42) code = light * tone > 0.95 ? 59.0 : light * tone > 0.65 ? 58.0 : 46.0;
        vec3 rgb = p_stone * (0.12 * tone + warm * light * tone * 1.35);
        return vec4(rgb, code);
    }
    float man = floor(p.x / 0.092);
    if (p.x > WALL && p.y < top + 0.075 && p.y > ground && fract(p.x / 0.092) < 0.42 && hash1(man + 8.0) > 0.45) {
        float k = floor((p.y - top) / cs.y);
        float mid = floor((man + 0.2) * 0.092 / cs.x);
        float duck = step(0.7, sin(u_time * 0.9 + man * 2.4));
        if (id.x == mid && k == 1.0 - duck) return vec4(p_stone * p_fire * (0.3 + light * 1.4), 111.0);
        if (id.x == mid && k == 0.0 && duck < 0.5) return vec4(p_stone * p_fire * (0.25 + light), 73.0);
    }

    // Trampled grass, visible only where something burns.
    if (p.y < ground) {
        float n = hash2(id);
        float deep = (ground - p.y) / 0.5;
        float l = light * (1.0 - 0.55 * clamp(deep, 0.0, 1.0));
        bool crest = p.y > ground - cs.y;
        if (crest) return vec4(vec3(0.75, 0.66, 0.5) * (warm * (l * 1.3 + 0.2) + 0.02), n > 0.6 ? 34.0 : n > 0.3 ? 44.0 : 95.0);
        if (n < 0.52 && l > 0.03) return vec4(vec3(0.6, 0.6, 0.4) * warm * l * 0.95, n < 0.1 ? 34.0 : n < 0.22 ? 44.0 : n < 0.36 ? 96.0 : 46.0);
        return vec4(0.0, 0.0, 0.0, 32.0);
    }
    // Low smoke over the field catches a little of the light.
    float smoke = fbm(vec2(p.x * 2.2 - u_time * 0.06, p.y * 4.5 + u_time * 0.05));
    float l = light * smoothstep(0.42, 0.75, smoke) * 0.36;
    if (l > 0.035) return vec4(p_fire * l, l < 0.09 ? 46.0 : l < 0.17 ? 58.0 : 126.0);
    return vec4(0.0, 0.0, 0.0, 32.0);
}
