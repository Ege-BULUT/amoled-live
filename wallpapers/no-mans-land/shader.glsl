// One light, hung in the air. The ground is a plane, so every shadow on it is exact.
const float HORIZON = 0.08;
const float HEAD = 0.62;   // eye height
const float DEPTH = 3.1;   // how far out the shell hangs
const float POST = 0.86;   // picket height

vec2 place(vec3 p) { return vec2(p.x / p.z, HORIZON + (p.y - HEAD) / p.z); }

// xy: screen position, z: brightness, w: seconds since it lit
vec4 drift(vec2 from, float age, float seed) {
    float fall = clamp(age / p_burn, 0.0, 1.0);
    float swing = sin(age * 1.35 + seed) * 0.045 * (1.0 + 0.4 * sin(age * 0.31));
    vec2 at = vec2(from.x + 0.35 * p_wind * fall, mix(from.y, HORIZON + 0.1, pow(fall, 1.15)));
    float power = smoothstep(0.0, 0.9, age) * smoothstep(1.0, 0.86, fall);
    power *= 0.9 + 0.1 * noise(vec2(age * 7.0, seed));
    return vec4(at + vec2(swing, 0.012 * cos(age * 2.7 + seed)), power, age);
}
// Crater field: one per square, some with water. x: height, y: 1 on water
vec2 mud(vec2 p) {
    vec2 id = floor(p / 1.25);
    vec2 c = (id + 0.5 + 0.3 * (vec2(hash2(id), hash2(id + 31.0)) - 0.5)) * 1.25;
    float size = 0.24 + 0.24 * hash2(id + 7.0);
    float q = length(p - c) / size;
    float h = q < 1.0 ? size * 0.5 * (q * q - 1.0) : 0.0;
    h += size * 0.26 * exp(-(q - 1.05) * (q - 1.05) * 14.0);
    float level = -size * 0.3;
    if (hash2(id + 13.0) > 0.35 && h < level) return vec2(level, 1.0);
    return vec2(h + 0.05 * noise(p * 5.0) + 0.02 * noise(p * 15.0), 0.0);
}
vec3 post(float row, float k) {
    float z = row < 0.5 ? 1.5 : 3.6;
    float gap = row < 0.5 ? 0.8 : 0.95;
    float r = hash2(vec2(k, row + 2.0));
    return vec3((k + 0.35 * (r - 0.5) + row * 0.37) * gap, POST * (0.82 + 0.3 * hash2(vec2(k, row + 5.0))), z + 0.3 * (r - 0.5));
}
float lean(float row, float k) { return 0.16 * (hash2(vec2(k, row + 11.0)) - 0.5); }

vec4 cell(vec2 uv) {
    vec2 cs = cell_size();
    vec2 h = floor(uv / cs);
    float wide = min(view().x, 1.7);

    // There is only ever one light: the old shell dies while the next one climbs.
    vec4 shell = mem(0, 0);
    vec4 rocket = mem(1, 0);
    vec2 top = shell.xy;
    vec4 star = drift(top, shell.z, shell.w);
    if (rocket.w > 0.5) star.z *= smoothstep(0.7, 0.0, rocket.z);
    float power = star.z;

    // The rocket on its way up: a thin line of sparks.
    bool flying = rocket.w > 0.5;
    float rise = flying ? rocket.z / 0.9 : 1.0 + shell.z / 0.9;
    if (rise < 1.25) {
        vec2 goal = flying ? rocket.xy : top;
        vec2 base = vec2(goal.x * 0.7 + 0.25, -0.95);
        float done = 1.0 - pow(1.0 - min(rise, 1.0), 2.0);
        vec2 head = mix(base, goal, done);
        vec2 tail = mix(base, goal, max(done - 0.28, 0.0));
        if (on_line(uv, tail, head) && hash2(h + floor(u_time * 14.0)) > 0.45) {
            float near = 1.0 - length(uv - head) / max(length(head - tail), 0.01);
            return vec4(p_star * vec3(1.0, 0.75, 0.5) * near * smoothstep(1.25, 1.0, rise), near > 0.85 ? 42.0 : 39.0);
        }
    }

    vec3 lamp = vec3(star.x * DEPTH, HEAD + (star.y - HORIZON) * DEPTH, DEPTH);
    // The shell itself, its shroud lines and canopy, and smoke bending with the wind.
    if (power > 0.02) {
        vec2 d = h - floor(star.xy / cs);
        float r = length(vec2(d.x * 0.5, d.y));
        if (r < 0.6) return vec4(p_star * power, 64.0);
        if (r < 1.7) return vec4(p_star * power * 0.85, 42.0);
        // It spits: short-lived sparks around the burning head.
        float spit = hash2(d + floor(u_time * 9.0) * 3.0);
        if (r < 4.5 && spit > 0.55 + r * 0.095) return vec4(p_star * power * (0.75 - r * 0.12), spit > 0.93 ? 43.0 : 39.0);
        vec2 hang = vec2(star.x - (star.x - top.x) * 0.02, star.y + 0.17);
        vec2 c = uv - hang;
        float dome = length(c / vec2(0.105, 0.075));
        if (c.y > 0.0 && dome < 1.0) return vec4(p_star * power * (0.9 - 0.5 * c.y / 0.075), c.y > 0.05 ? 95.0 : mod(h.x, 3.0) < 0.5 ? 41.0 : 40.0);
        if (c.y <= 0.0 && uv.y > star.y + 0.02) {
            if (on_line(uv, star.xy, hang + vec2(-0.1, 0.0))) return vec4(p_star * power * 0.4, 92.0);
            if (on_line(uv, star.xy, hang + vec2(0.1, 0.0))) return vec4(p_star * power * 0.4, 47.0);
        }
        float up = uv.y - star.y;
        float path = star.x - (star.x - top.x) * clamp(up / max(top.y - star.y, 0.05), 0.0, 1.0) - 0.1 * p_wind * up;
        float smoke = noise(vec2(uv.x * 14.0, uv.y * 7.0 - u_time * 0.5)) * exp(-abs(uv.x - path - 0.05 * sin(up * 9.0 - u_time * 0.4)) * 26.0) * exp(-up * 1.8);
        if (up > 0.2 && smoke > 0.24) return vec4(p_star * smoke * power * 0.5, 126.0);
    }

    // Trench in the foreground: sandbags, and two men keeping their heads down.
    float lip = -0.8 + 0.035 * sin(uv.x * 3.1 + 0.6) + 0.02 * sin(uv.x * 11.0);
    float row = floor((lip - uv.y) / cs.y);
    vec2 face = vec2(0.0);
    for (int i = 0; i < 2; i++) {
        vec2 man = vec2(i == 0 ? -0.46 * wide : 0.33 * wide, lip - 0.004 + 0.014 * sin(u_time * 0.4 + float(i) * 2.0));
        vec2 c = uv - man;
        float bowl = length(c / vec2(0.075, 0.07));
        bool brim = abs(c.x) < 0.112 && c.y > 0.0 && c.y < cs.y;
        if (brim || (c.y > 0.0 && bowl < 1.0)) {
            vec2 to = normalize(star.xy - man);
            float rim = brim ? 0.55 : pow(max(dot(normalize(c + 0.001), to), 0.0), 1.5) * smoothstep(0.35, 1.0, bowl);
            return vec4(p_star * (rim * power * 0.95 + 0.012), brim ? 61.0 : rim > 0.5 ? 37.0 : rim > 0.12 ? 58.0 : 32.0);
        }
    }
    if (uv.y < lip) {
        float shift = mod(row, 2.0) * 4.0;
        float bag = mod(h.x + shift, 9.0);
        float tone = hash2(vec2(floor((h.x + shift) / 9.0), row));
        // Only the upper faces see the star.
        float lit = power * exp(-row * 0.42) * (0.6 + 0.5 * tone) / (0.6 + 0.9 * abs(uv.x - star.x));
        float code = bag < 0.5 ? 40.0 : bag > 7.5 ? 41.0 : row < 0.5 ? 34.0 : tone > 0.7 ? 46.0 : 95.0;
        return vec4(p_star * vec3(0.92, 0.86, 0.72) * lit, lit < 0.02 ? 32.0 : code);
    }

    // Wire and pickets, near rows over far ones.
    vec4 best = vec4(0.0, 0.0, 0.0, 32.0);
    for (int r = 0; r < 2; r++) {
        float line = float(r);
        float z = r == 0 ? 1.5 : 3.6;
        float gap = r == 0 ? 0.8 : 0.95;
        float k0 = floor(uv.x * z / gap - line * 0.37 / gap);
        for (int j = -1; j < 2; j++) {
            float k = k0 + float(j);
            vec3 a = post(line, k);
            vec3 b = post(line, k + 1.0);
            vec2 a0 = place(vec3(a.x, 0.0, a.z));
            vec2 a1 = place(vec3(a.x + lean(line, k), a.y, a.z));
            vec2 b0 = place(vec3(b.x, 0.06, b.z));
            vec2 b1 = place(vec3(b.x + lean(line, k + 1.0), b.y, b.z));
            vec3 to = lamp - vec3(a.x, 0.3, a.z);
            float lit = min(power * (r == 0 ? 6.5 : 4.0) / (1.2 + dot(to, to)), 1.2);
            if (on_line(uv, a0, a1)) {
                float up = (uv.y - a0.y) / (a1.y - a0.y);
                return vec4(p_star * lit * 1.05, abs(fract(up * 2.6) - 0.5) < 0.12 ? 111.0 : line_code(uv, a0, a1));
            }
            vec2 sag = vec2(0.0, -0.045 / a.z * 2.0) * (0.6 + hash2(vec2(k, line)));
            vec2 m1 = (a1 + b1) * 0.5 + sag;
            vec2 m2 = mix(a1, b0, 0.5) + sag * 0.6;
            vec2 low = mix(a0, a1, 0.35);
            bool hit = false;
            vec2 p1 = a1;
            vec2 p2 = m1;
            if (on_line(uv, a1, m1)) hit = true;
            else if (on_line(uv, m1, b1)) { hit = true; p1 = m1; p2 = b1; }
            else if (on_line(uv, a1, m2)) { hit = true; p2 = m2; }
            else if (on_line(uv, m2, b0)) { hit = true; p1 = m2; p2 = b0; }
            else if (on_line(uv, low, mix(b0, b1, 0.6))) { hit = true; p1 = low; p2 = mix(b0, b1, 0.6); }
            if (hit && best.a < 33.0) {
                bool barb = mod(h.x + floor(k * 3.0) + float(r), r == 0 ? 7.0 : 5.0) < 0.5;
                best = vec4(p_star * lit * (barb ? 1.0 : 0.7), barb ? 120.0 : line_code(uv, p1, p2));
            }
        }
    }
    if (best.a > 33.0) return best;

    if (uv.y > HORIZON) {
        // What is left of a wood, on the skyline.
        float x = uv.x * 5.5;
        float id = floor(x);
        float tall = 0.05 + 0.2 * pow(hash1(id + 3.0), 2.0);
        float mid = 0.5 + 0.35 * (hash1(id + 8.0) - 0.5) + (uv.y - HORIZON) * 0.8 * (hash1(id + 5.0) - 0.5);
        float girth = 0.055 * (1.0 - 0.5 * (uv.y - HORIZON) / tall);
        float off = fract(x) - mid;
        if (hash1(id) > 0.35 && uv.y - HORIZON < tall) {
            float side = sign(star.x - uv.x);
            float glow = power * 0.5 / (0.35 + 2.5 * abs(uv.x - star.x));
            if (abs(off) < girth) return vec4(p_star * glow * (off * side > 0.0 ? 0.9 : 0.3), uv.y - HORIZON > tall - cs.y ? 39.0 : 73.0);
            float limb = (uv.y - HORIZON - tall * 0.62) - abs(off) * 0.12;
            if (hash1(id + 1.0) > 0.5 && abs(limb) < cs.y * 0.5 && abs(off) < 0.26 && off * (hash1(id + 2.0) - 0.5) > 0.0) return vec4(p_star * glow * 0.5, off > 0.0 ? 47.0 : 92.0);
        }
        return vec4(0.0, 0.0, 0.0, 32.0);
    }

    // The ground.
    float z = HEAD / (HORIZON - uv.y);
    vec2 g = vec2(uv.x * z, z);
    if (z > 26.0 || power < 0.01) return vec4(0.0, 0.0, 0.0, 32.0);
    vec2 m = mud(g);
    float e = 0.03 + 0.012 * z;
    vec3 nrm = normalize(vec3(m.x - mud(g + vec2(e, 0.0)).x, e, m.x - mud(g + vec2(0.0, e)).x));
    vec3 to = lamp - vec3(g.x, 0.0, g.y);
    float far = dot(to, to);
    vec3 l = to / sqrt(far);
    float lit = power * 13.0 / (2.0 + far * 1.25) * smoothstep(26.0, 9.0, z);

    if (m.y > 0.5) {
        // Shell-hole water: black, except where it finds the star.
        float ripple = 0.02 * sin(g.y * 40.0 + u_time * 1.5) + 0.012 * sin(g.x * 31.0 - u_time);
        float mirror = exp(-abs(uv.x - star.x + ripple) * 20.0) + 0.1;
        return vec4(p_star * min(lit * 2.2, 1.0) * mirror, mirror > 0.4 ? 61.0 : 126.0);
    }
    float shade = 1.0;
    for (int r = 0; r < 2; r++) {
        float line = float(r);
        float gap = r == 0 ? 0.8 : 0.95;
        // Follow the light back to this row and test the pickets around that point.
        float pz = r == 0 ? 1.5 : 3.6;
        float s = (pz - g.y) / (lamp.z - g.y + 0.0001);
        if (s < -0.1 || s > 1.0) continue;
        float cross_x = mix(g.x, lamp.x, s);
        float k0 = floor(cross_x / gap - line * 0.37 / gap + 0.5);
        for (int j = -1; j < 2; j++) {
            vec3 a = post(line, k0 + float(j));
            vec2 dir = a.xz - lamp.xz;
            float reach = a.y / max(lamp.y - a.y, 0.05);
            float d = sd_seg(g, a.xz, a.xz + dir * reach + vec2(lean(line, k0 + float(j)), 0.0) * (1.0 + reach));
            shade = min(shade, smoothstep(0.018, 0.04 + 0.006 * z, d));
        }
    }
    float slope = max(dot(nrm, l), 0.0);
    lit *= (0.03 + 1.35 * slope * slope) * (0.06 + 0.94 * shade);
    lit = lit * 1.25 / (0.75 + lit * 0.75);
    float grit = hash2(h * vec2(1.0, 1.7));
    float level = lit * (0.75 + 0.5 * grit);
    float code = level < 0.05 ? 32.0 : level < 0.13 ? (grit > 0.5 ? 46.0 : 32.0) : level < 0.26 ? (grit > 0.6 ? 44.0 : 46.0) : level < 0.42 ? 58.0 : level < 0.62 ? 59.0 : grit > 0.5 ? 37.0 : 105.0;
    return vec4(p_star * vec3(0.95, 0.9, 0.78) * min(lit * 1.15 + 0.05, 1.0), code);
}
