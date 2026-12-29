// The nave is carved out of solid stone: pointed tunnels that cross each other.
// What is left standing between them is the pillars.
const float BAY = 1.7;
const float FLOOR_Y = -0.92;
const float AISLE = 1.22; // four of them on each side, so a very wide screen still looks between pillars

// Distance to a pointed tunnel wall, positive inside. x across, y up.
float pointed(float x, float y, float spring, float half_width, float lean) {
    float ax = abs(x);
    if (y < spring) return half_width - ax;
    return half_width + lean - length(vec2(ax + lean, y - spring));
}
float bay_z(float z) { return mod(z + BAY * 0.5, BAY) - BAY * 0.5; }

float nave(vec3 p) {
    float z = bay_z(p.z);
    float edge = BAY * 0.5 - abs(z); // distance to the pillar line
    float x = abs(p.x);
    // Ribs: one across at every pillar, two on the diagonal of each bay.
    float diag = abs(x / 0.95 - abs(z) / (BAY * 0.5));
    float up = smoothstep(0.75, 1.0, p.y);
    float rib = 0.075 * smoothstep(0.1, 0.06, edge) + 0.05 * smoothstep(0.1, 0.05, diag) * up;
    float main_hall = pointed(p.x, p.y, 0.9, 0.95, 0.5) - rib;
    float side = x - 1.75;
    side -= AISLE * clamp(floor(side / AISLE + 0.5), 0.0, 3.0);
    float arcade = min(pointed(z, p.y, 0.35, 0.62, 0.3), 2.1 + AISLE * 3.0 - x);
    float aisle = pointed(side, p.y, 0.5, 0.42, 0.2);
    float space = max(main_hall, max(arcade, aisle));
    // Pillars are bundles of thin shafts, with a base and a capital.
    float shaft = 0.022 * abs(sin((x - z) * 26.0)) * smoothstep(1.0, 0.7, p.y) * smoothstep(0.3, 0.15, edge);
    float ring = smoothstep(0.05, 0.02, abs(p.y - 0.4)) + smoothstep(-0.74, -0.8, p.y);
    space += shaft - 0.045 * ring * smoothstep(0.34, 0.22, edge);
    return min(space, p.y - FLOOR_Y);
}
// The monk, relative to his own feet.
float monk(vec3 p) {
    p.x -= 0.012 * sin(u_time * 4.2 * p_pace);
    float folds = 0.012 * sin(atan(p.z, p.x) * 7.0) * smoothstep(0.5, 0.0, p.y);
    float r = mix(0.21, 0.085, smoothstep(0.0, 0.62, p.y)) + folds;
    float robe = max(length(p.xz) - r, max(-p.y, p.y - 0.62)) * 0.8;
    float hood = length((p - vec3(0.0, 0.69, 0.0)) * vec3(1.0, 0.82, 0.95)) - 0.088;
    vec3 a = p - vec3(0.08, 0.5, 0.0);
    vec3 b = vec3(0.13, -0.03, 0.17);
    float arm = length(a - b * clamp(dot(a, b) / dot(b, b), 0.0, 1.0)) - 0.042;
    return smin(smin(robe, hood, 0.07), arm, 0.05);
}

// Characters by surface: floor, vault and upright stone each have their own steps.
float stone_code(vec3 n, float l) {
    if (n.y > 0.7) return l < 0.14 ? 46.0 : l < 0.32 ? 45.0 : l < 0.6 ? 61.0 : 37.0;
    if (n.y < -0.3) return l < 0.12 ? 39.0 : l < 0.26 ? 94.0 : l < 0.5 ? (n.x > 0.0 ? 40.0 : 41.0) : 38.0;
    return l < 0.1 ? 46.0 : l < 0.2 ? 58.0 : l < 0.36 ? 33.0 : l < 0.6 ? 124.0 : 72.0;
}

vec4 cell(vec2 uv) {
    float walk = u_time * 0.34 * p_pace;
    float bob = 0.018 * sin(u_time * 4.2 * p_pace + 0.7);
    vec2 look = abs(u_pointer.x) < 8.0 ? u_pointer * vec2(0.16, 0.09) : vec2(0.05 * sin(u_time * 0.11), 0.0);
    vec3 ro = vec3(0.16, -0.12 + bob, walk);
    // Past the edge of one screen the lens gets gentler, or three screens would be all stretched wall.
    float past = max(abs(uv.x) - 1.8, 0.0);
    float across = uv.x + sign(uv.x) * (1.5 * log(1.0 + past / 1.5) - past);
    vec3 rd = normalize(vec3(across + look.x, uv.y + 0.13 + look.y, 1.55));
    vec3 feet = vec3(-0.1, FLOOR_Y, walk + 1.75);
    vec3 wick = feet + vec3(0.23, 0.57 + 0.4 * bob, 0.19);
    float flick = 0.86 + 0.2 * (noise(vec2(u_time * 5.0, 1.0)) - 0.3);

    // The flame itself, drawn over everything it is in front of.
    vec3 toward = wick - ro;
    vec2 at = toward.xy / toward.z * 1.55 - vec2(look.x, 0.13 + look.y);
    vec2 cs = cell_size();
    vec2 id = floor(uv / cs + 0.01);
    vec2 f = id - floor(at / cs + 0.01);
    float lean = noise(vec2(u_time * 3.0, 5.0)) - 0.5;
    if (f.y >= 0.0 && f.y < 8.0) {
        // A drop of light, five characters wide, that leans and stretches at the tip.
        float tall = 7.0 + 1.6 * lean;
        float off = abs(f.x - lean * f.y * 0.4) - (f.y < 1.0 ? 1.6 : 2.7 * sqrt(1.0 - min(f.y / tall, 1.0)));
        if (off < 0.0 && f.y < tall) {
            float heart = clamp(-off * 0.8 - f.y * 0.05, 0.0, 1.0);
            return vec4(mix(p_flame * vec3(1.0, 0.82, 0.62), vec3(1.0, 0.96, 0.84), heart), f.y > tall - 1.6 ? 94.0 : heart > 0.4 ? 64.0 : f.x < 0.0 ? 40.0 : 41.0);
        }
    }
    if (abs(f.x) < 1.5 && f.y < 0.0 && f.y > -5.0) return vec4(p_flame * (0.95 + 0.13 * f.y), f.x == 0.0 ? 72.0 : 124.0);

    float t = 0.3;
    bool hit = false;
    bool man = false;
    for (int i = 0; i < 80; i++) {
        vec3 p = ro + rd * t;
        float a = nave(p) * 0.85;
        float b = monk(p - feet);
        float d = min(a, b);
        if (d < 0.003 * t) { hit = true; man = b < a; break; }
        t += d;
        if (t > 2.0 + 5.0 * p_reach) break;
    }
    // Dust hangs in the light, and a thread of smoke goes up from the wick.
    vec2 rise = uv - at - vec2(0.0, cs.y * 8.0);
    float thread = at.x + (0.012 + 0.09 * rise.y) * sin(rise.y * 9.0 - u_time * 1.1) * smoothstep(0.0, 0.3, rise.y);
    vec4 air = vec4(0.0, 0.0, 0.0, 32.0);
    if (rise.y > 0.0 && abs(uv.x - thread) < cs.x * 0.6) air = vec4(p_flame * vec3(0.8, 0.86, 1.0) * 0.34 * exp(-rise.y * 3.0), 39.0 + 2.0 * floor(hash2(id) * 1.99));
    float mote = hash2(floor((uv + vec2(0.02 * sin(u_time * 0.2), u_time * 0.013)) / cs));
    if (mote > 0.984) air = vec4(p_flame * 0.75 * exp(-length(uv - at) * 3.2) * (0.6 + 0.4 * sin(u_time * 0.9 + mote * 900.0)), 46.0);
    if (air.g < 0.05) air = vec4(0.0, 0.0, 0.0, 32.0);
    if (!hit) return air;
    vec3 p = ro + rd * t;
    vec3 l = wick - p;
    float dist = length(l);
    l /= dist;
    if (dist > 4.6 * p_reach) return air;
    vec2 e = vec2(0.008, -0.008);
    vec3 n;
    if (man) {
        vec3 q = p - feet;
        n = e.xyy * monk(q + e.xyy) + e.yyx * monk(q + e.yyx) + e.yxy * monk(q + e.yxy) + e.xxx * monk(q + e.xxx);
    } else {
        n = e.xyy * nave(p + e.xyy) + e.yyx * nave(p + e.yyx) + e.yxy * nave(p + e.yxy) + e.xxx * nave(p + e.xxx);
    }
    n = normalize(n);

    float shade = 1.0;
    float s = 0.04;
    for (int i = 0; i < 26; i++) {
        vec3 q = p + n * 0.02 + l * s;
        float c = min(nave(q), monk(q - feet));
        shade = min(shade, clamp(0.5 + 9.0 * c / s, 0.0, 1.0));
        s += max(c, 0.03);
        if (s > dist - 0.05 || shade < 0.02) break;
    }
    if (man) shade = max(shade, 0.35);
    float fall = p_reach / (0.25 + 1.15 * dist * dist / p_reach);
    float lit = max(dot(n, l), 0.0) * shade * fall * flick * 2.1;
    lit = 1.0 - exp(-lit * 1.5);

    vec3 base = man ? vec3(0.5, 0.36, 0.26) : p_stone;
    // Paving: worn slabs, two tones.
    if (n.y > 0.7 && !man) {
        vec2 slab = floor(p.xz / vec2(0.32, 0.425));
        base *= 0.55 + 0.45 * mod(slab.x + slab.y, 2.0) + 0.2 * (hash2(slab) - 0.5);
    }
    bool joint = !man && abs(n.y) < 0.3 && fract(p.y * 4.6) < 0.1;
    float grain = 0.82 + 0.36 * noise(p.xy * 9.0 + p.z * 7.0);
    vec3 rgb = base * p_flame * lit * grain * 1.25;
    // A little moon gets in from the far side of the outer aisles.
    if (!man) rgb += vec3(0.5, 0.68, 1.0) * 0.5 * max(dot(n, vec3(0.0, 0.3, -0.954)), 0.0) * smoothstep(2.1, 3.0, abs(p.x)) * grain;
    // Light coming round the edge of the habit, so he reads as a man and not a hole.
    // The flame is close to his sleeve and hood, and wraps a little round the folds.
    if (man) rgb += p_flame * flick * (0.5 * pow(1.0 - max(dot(n, -rd), 0.0), 2.2) + 1.1 * smoothstep(-0.25, 0.9, dot(n, l)) * exp(-dist * 2.6));
    float level = max(rgb.r, max(rgb.g, rgb.b));
    // Far stone breaks up into the dark instead of ending at a line.
    if (level < 0.13 + 0.1 * hash2(id)) return air;
    if (!man) rgb *= 0.72 + 0.45 * smoothstep(0.1, 0.7, level);
    float code = man ? (level < 0.2 ? 59.0 : level < 0.42 ? 123.0 : 125.0) : stone_code(n, level);
    if (joint) { code = 95.0; rgb *= 0.7; }
    return vec4(rgb * (man || n.y > 0.7 ? 1.05 : 0.8), code);
}
