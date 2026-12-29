bool seg(vec2 p, vec2 a, vec2 b) { float k = world(); return on_line(p / k, a / k, b / k); }
float seg_code(vec2 p, vec2 a, vec2 b) { float k = world(); return line_code(p / k, a / k, b / k); }

vec4 cell(vec2 uv) {
    vec2 p = to_world(uv);
    vec2 cs = cell_size() * world();
    vec2 id = floor(p / cs);
    vec3 warm = mix(p_fire, vec3(1.0, 0.8, 0.55), 0.35); // firelight once it lands on something
    vec3 cold = p_stone * vec3(0.52, 0.72, 1.1); // and what the moon leaves for the rest
    float flick = 0.85 + 0.3 * (noise(vec2(u_time * 9.0, 3.0)) - 0.5);

    // Every burning pot is a lamp. One in the air also drags a pool of light along the ground.
    float light = 0.0;
    float pool = 0.0;
    for (int i = 0; i < SHOTS; i++) {
        vec4 shot = mem(i, 1);
        if (shot.z > 32.0) continue;
        vec2 at = pot_at(shot);
        float d = length(p - at - vec2(0.0, 0.05));
        light += burn(shot.z) * exp(-d * 3.1 / p_reach) * 1.25;
        if (shot.z < SWING + FLIGHT) pool += exp(-abs(p.x - at.x) * 5.0 / p_reach) * exp(-max(at.y - p.y, 0.0) * 0.8);
    }
    // Several fires together must not wash the wall out.
    light = (1.0 - exp(-light * 1.1)) * flick;
    pool = light + pool * 0.75;

    // Pots, their tails, and what they leave burning.
    float plume = 0.0;
    float under = 0.0;
    float curl = noise(vec2(p.x * 6.0 - u_time * 0.2, p.y * 7.0 - u_time * 0.45));
    for (int i = 0; i < SHOTS; i++) {
        vec4 shot = mem(i, 1);
        if (shot.z > 32.0) continue;
        vec2 at = pot_at(shot);
        float after = shot.z - SWING - FLIGHT;
        vec2 c = floor(at / cs);
        if (after < 0.0) {
            vec2 k = id - c;
            if (abs(k.y) < 1.5 && abs(k.x) + abs(k.y) < 3.5) {
                bool core = k.y == 0.0 && abs(k.x) < 2.5;
                return vec4(core ? vec3(1.0, 0.95, 0.8) : mix(p_fire, vec3(1.0, 0.85, 0.5), 0.5), core ? 64.0 : k.y == 0.0 ? 42.0 : 37.0);
            }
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
            float power = burn(shot.z) * (0.88 + 0.12 * sin(u_time * 1.1 + shot.x * 40.0));
            // Smoke climbs, widens and leans with the wind. Only its foot is lit.
            vec2 rise = p - at;
            if (rise.y > 0.0) {
                float off = abs(rise.x - 0.42 * rise.y * rise.y - (curl - 0.5) * 0.35 * rise.y) / (0.05 + 0.2 * rise.y);
                float here = max(1.0 - off, 0.0) * min(power * 2.0, 1.0);
                plume += here * exp(-rise.y * 1.3);
                under += here * exp(-rise.y * 3.2) * power;
                // Embers go up with it.
                float up = floor(rise.y / cs.y);
                float spark = hash2(vec2(id.x - floor(up * up * 0.02), up - floor(u_time * 7.0) + shot.x * 90.0));
                if (off < 1.2 && spark > 0.965 + 0.05 * rise.y) return vec4(mix(p_fire, vec3(1.0, 0.85, 0.5), 0.4) * min(1.0, 0.3 + power) * exp(-rise.y * 1.8), spark > 0.985 ? 42.0 : 46.0);
            }
            vec2 f = rise / vec2(0.06 + 0.06 * power, 0.13 * power + 0.03);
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
        float l = min(0.04 + pool * 1.3, 1.0);
        vec3 dim = cold * 0.36;
        vec2 b = abs(p - box);
        if (b.x < 0.052 && b.y < 0.05) return vec4(wood * warm * l * 1.1 + dim, b.x > 0.036 ? 124.0 : 35.0);
        if (seg(p, tip, butt)) return vec4(wood * warm * l * 1.2 + dim * 1.3, seg_code(p, tip, butt));
        vec2 left = vec2(o.x - 0.17, g);
        vec2 right = vec2(o.x + 0.17, g);
        if (seg(p, left, o) || seg(p, right, o)) return vec4(wood * warm * l + dim, p.x < o.x ? 47.0 : 92.0);
        if (seg(p, left + vec2(-0.06, 0.02), right + vec2(0.06, 0.02))) return vec4(wood * warm * l + dim, 61.0);
        if (seg(p, mix(left, o, 0.45), mix(right, o, 0.45))) return vec4(wood * warm * l + dim, 45.0);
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
            if (code != 32.0) return vec4((p_stone * 0.5 + 0.5) * warm * (0.06 + pool * 1.3) + cold * (row > 5.0 ? 0.5 : 0.32), code);
        }
    }

    // Their camp, which only a very wide screen gets to see.
    if (p.x < -2.0 && p.y > ground) {
        float x = (floor(p.x / 0.86) + 0.5) * 0.86;
        vec2 foot = vec2(x, land(x));
        vec2 peak = foot + vec2(0.0, 0.25);
        if (seg(p, peak, peak + vec2(0.0, 0.07))) return vec4(cold * 0.4, 124.0);
        if (seg(p, foot - vec2(0.21, 0.0), peak) || seg(p, foot + vec2(0.21, 0.0), peak)) return vec4(cold * 0.4 + warm * 0.12, p.x < x ? 47.0 : 92.0);
        vec2 q = p - foot;
        float glow = hash1(x) > 0.35 ? 0.62 * flick * exp(-length(q * vec2(1.0, 0.7)) * 9.0) : 0.0;
        if (glow > 0.05 && q.y < 0.25 - abs(q.x) * 1.2) return vec4(warm * glow, glow > 0.4 ? 37.0 : glow > 0.2 ? 58.0 : 46.0);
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
        bool cap = p.y > top - cs.y;
        if (cap) { code = 77.0; tone = 1.4; }
        // Out of reach of the fires most joints are lost in the dark.
        else if (light * tone < 0.16 && hash2(vec2(floor((id.x + floor(hash1(course) * 9.0)) / 9.0), course + 40.0)) > 0.3 + light * 4.0) code = 32.0;
        bool loop_hole = mod(id.x, 17.0) == 5.0 && mod(id.y, 11.0) > 7.0 && p.y < top - 0.12;
        if (loop_hole) return vec4(0.0, 0.0, 0.0, 32.0);
        // Close to a fire even the faces of the blocks show.
        if (code == 32.0 && light * tone > 0.42) code = light * tone > 0.95 ? 59.0 : light * tone > 0.65 ? 58.0 : 46.0;
        vec3 rgb = cold * (cap ? 0.36 : 0.13) + p_stone * warm * light * tone * 1.2;
        return vec4(rgb, code);
    }
    float man = floor(p.x / 0.092);
    if (p.x > WALL && p.y < top + 0.075 && p.y > ground && fract(p.x / 0.092) < 0.42 && hash1(man + 8.0) > 0.45) {
        float k = floor((p.y - top) / cs.y);
        float mid = floor((man + 0.2) * 0.092 / cs.x);
        float duck = step(0.7, sin(u_time * 0.9 + man * 2.4));
        if (id.x == mid && k == 1.0 - duck) return vec4(p_stone * p_fire * light * 1.4 + cold * 0.35, 111.0);
        if (id.x == mid && k == 0.0 && duck < 0.5) return vec4(p_stone * p_fire * light + cold * 0.28, 73.0);
    }

    // Trampled grass, visible only where something burns.
    if (p.y < ground) {
        float n = hash2(id);
        float deep = (ground - p.y) / 0.5;
        float l = pool * (1.0 - 0.55 * clamp(deep, 0.0, 1.0));
        bool crest = p.y > ground - cs.y;
        if (crest) return vec4(vec3(0.75, 0.66, 0.5) * warm * l * 1.3 + cold * 0.2, n > 0.6 ? 34.0 : n > 0.3 ? 44.0 : 95.0);
        if (n < 0.52 && l > 0.03) return vec4(vec3(0.6, 0.6, 0.4) * warm * l * 0.95, n < 0.1 ? 34.0 : n < 0.22 ? 44.0 : n < 0.36 ? 96.0 : 46.0);
        return vec4(0.0, 0.0, 0.0, 32.0);
    }
    // A thin moon, the only other light. Smoke gets in front of it.
    vec2 m = p - vec2(0.38, tall() ? 1.75 : 0.74);
    float smoke = fbm(vec2(p.x * 2.2 - u_time * 0.06, p.y * 4.5 + u_time * 0.05));
    float veil = smoothstep(0.42, 0.75, smoke);
    float far = length(m);
    if (far < 0.075 && length(m - vec2(-0.034, 0.007)) > 0.07) return vec4(vec3(0.86, 0.93, 1.0) * (1.0 - 0.75 * veil), far > 0.062 ? 37.0 : 64.0);
    // Smoke over the field: fire below, moon above.
    plume = min(plume * (0.35 + 0.9 * curl), 1.0);
    vec3 rgb = warm * (light * veil * 0.5 + (1.0 - exp(-under)) * (0.3 + 0.9 * curl)) + cold * (veil * 0.42 * exp(-far * 2.4) + plume * 0.24);
    float l = max(rgb.r, max(rgb.g, rgb.b));
    l *= 0.75 + 0.5 * hash2(id);
    if (l > 0.045) return vec4(rgb, l < 0.1 ? 46.0 : l < 0.2 ? 58.0 : l < 0.34 ? 126.0 : 115.0);
    return vec4(0.0, 0.0, 0.0, 32.0);
}
