float ell(vec3 p, vec3 r) { return (length(p / r) - 1.0) * min(r.x, min(r.y, r.z)); }
float bone(vec3 p, vec3 a, vec3 b, float ra, float rb) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - mix(ra, rb, h);
}
// She leans out to the left over the drop. x along her spine, y up, z towards you.
float beast(vec3 q) {
    vec3 p = vec3(q.x, q.y, abs(q.z)); // limbs, wings and horns come in pairs
    float d = ell(p - vec3(0.42, 0.05, 0.0), vec3(0.4, 0.25, 0.23));
    d = smin(d, ell(p - vec3(0.72, 0.02, 0.12), vec3(0.24, 0.26, 0.16)), 0.1);
    d = smin(d, bone(p, vec3(0.16, 0.12, 0.0), vec3(-0.24, 0.3, 0.0), 0.17, 0.11), 0.12);
    // Spine ridges.
    d -= 0.014 * sin(p.x * 40.0) * smoothstep(0.0, 0.3, p.y) * smoothstep(-0.2, 0.1, p.x);
    // Skull, snout, and a jaw that has been open for centuries.
    vec3 h = p - vec3(-0.36, 0.34, 0.0);
    // Head and wing are half the work, so a ray only pays for them when it is near.
    if (length(h - vec3(0.03, 0.04, 0.08)) - 0.46 < d) {
    float head = ell(h, vec3(0.17, 0.13, 0.125));
    head = smin(head, bone(h, vec3(-0.1, 0.0, 0.0), vec3(-0.33, -0.015, 0.0), 0.085, 0.05), 0.06);
    head = smin(head, bone(h, vec3(-0.04, -0.09, 0.0), vec3(-0.27, -0.17, 0.0), 0.05, 0.034), 0.045);
    head = smin(head, bone(h, vec3(-0.17, 0.075, 0.045), vec3(0.02, 0.12, 0.09), 0.026, 0.03), 0.03);
    head = max(head, 0.034 - length((h - vec3(-0.1, 0.055, 0.105)) * vec3(0.8, 1.3, 1.0)));
    head = min(head, bone(h, vec3(-0.29, -0.05, 0.03), vec3(-0.3, -0.105, 0.03), 0.014, 0.004));
    d = smin(d, head, 0.05);
    // Horns sweep back, ears under them.
    d = min(d, bone(h, vec3(0.03, 0.1, 0.06), vec3(0.2, 0.24, 0.1), 0.036, 0.024));
    d = min(d, bone(h, vec3(0.2, 0.24, 0.1), vec3(0.4, 0.23, 0.13), 0.024, 0.005));
    d = min(d, bone(h, vec3(0.08, 0.0, 0.11), vec3(0.24, 0.06, 0.2), 0.035, 0.006));
    }
    // Forelegs grip the ledge, haunches fold behind them.
    d = smin(d, bone(p, vec3(0.14, 0.04, 0.17), vec3(0.02, -0.2, 0.22), 0.085, 0.06), 0.06);
    d = smin(d, bone(p, vec3(0.02, -0.2, 0.22), vec3(-0.1, -0.33, 0.22), 0.058, 0.042), 0.03);
    float claw = bone(vec3(p.x, p.y, mod(p.z - 0.155, 0.05) - 0.025), vec3(-0.1, -0.33, 0.0), vec3(-0.19, -0.39, 0.0), 0.024, 0.006);
    if (p.z > 0.15 && p.z < 0.3) d = min(d, claw);
    d = smin(d, bone(p, vec3(0.74, 0.05, 0.2), vec3(0.42, -0.14, 0.28), 0.12, 0.07), 0.05);
    d = smin(d, bone(p, vec3(0.42, -0.14, 0.28), vec3(0.56, -0.33, 0.27), 0.06, 0.05), 0.04);
    // Bat wing: arm up to a clawed wrist, three fingers back from it, skin sagging between.
    vec3 w = p - vec3(0.38, 0.2, 0.14);
    w.z -= 0.25 * w.y;
    float away = sd_box3(w - vec3(0.36, 0.3, 0.0), vec3(0.42, 0.33, 0.04), 0.0) * 0.9;
    if (away > 0.05) return min(d, away);
    vec3 wrist = vec3(0.14, 0.5, 0.0);
    float sag = 0.035 * abs(sin(atan(w.y - wrist.y, w.x - wrist.x) * 4.6 + 0.5));
    float skin = max(abs(w.z) - 0.014, max((w.y - 3.6 * w.x - 0.02) * 0.27, max(w.y - 0.54 - 0.12 * w.x, length(w.xy - wrist.xy) - 0.62 + sag)));
    skin = max(skin, 0.1 * w.x - w.y);
    float finger = smin(bone(w, vec3(0.0), wrist, 0.036, 0.024), bone(w, wrist, wrist + vec3(-0.05, 0.09, 0.0), 0.02, 0.004), 0.02);
    finger = min(finger, bone(w, wrist, vec3(0.74, 0.6, 0.0), 0.02, 0.007));
    finger = min(finger, bone(w, wrist, vec3(0.68, 0.26, 0.0), 0.018, 0.007));
    finger = min(finger, bone(w, wrist, vec3(0.42, 0.0, 0.0), 0.016, 0.007));
    return min(d, smin(skin * 0.7, finger, 0.02));
}
float ledge(vec3 p) {
    // Moulded cornice: three steps, the upper ones stand out further.
    float a = max(abs(p.y + 0.45) - 0.05, max(-p.x - 0.14, abs(p.z) - 0.62));
    float b = max(abs(p.y + 0.57) - 0.07, max(-p.x - 0.02, abs(p.z) - 0.54));
    float c = max(p.y + 0.64, max(0.14 - p.x, abs(p.z) - 0.46));
    return min(a, min(b, c));
}
float scene(vec3 p) {
    float near = sd_box3(p - vec3(0.12, 0.2, 0.0), vec3(0.88, 0.62, 0.42), 0.0);
    return min(near > 0.1 ? near : beast(p), ledge(p));
}

// Seconds since the last strike, and its number. Never two within half a period.
vec2 strike() {
    float n = floor(u_time / p_strikes);
    float at = (n + 0.4 * hash1(n + 2.0)) * p_strikes;
    if (u_time < at) {
        n -= 1.0;
        at = (n + 0.4 * hash1(n + 2.0)) * p_strikes;
    }
    return vec2(u_time - at, n);
}
// Soft swell and slow fade: a wash of light, not a strobe.
float glow_at(float age) { return smoothstep(0.0, 0.35, age) * exp(-max(age - 0.35, 0.0) * 0.95); }

// Far roofs: spires, black against the lit cloud.
float roofs(float x) {
    float h = -0.82 + 0.06 * noise(vec2(x * 3.0, 1.0));
    float mine = floor((x + 2.1) / 0.52);
    for (int i = -1; i < 2; i++) {
        float k = mine + float(i);
        float dx = abs(x + 2.1 - k * 0.52 - 0.24 * hash1(k + 40.0));
        float tall = 0.3 + 0.55 * hash1(k + 50.0);
        h = max(h, -0.82 + tall - dx * (6.0 + 5.0 * hash1(k + 60.0)));
        if (dx < 0.09) h = max(h, -0.82 + tall * 0.42);
    }
    return h;
}
// The bolt bends at fixed heights, so neighbouring pieces share their corners.
float bend(float step_y, float seed) { return 0.2 * (hash2(vec2(step_y, seed)) - 0.5) + 0.12 * sin(step_y * 0.7 + seed); }

vec4 cell(vec2 uv) {
    vec2 cs = cell_size();
    vec2 st = strike();
    float flash = glow_at(st.x);
    bool wide = view().x > 1.2;
    vec2 seat = wide ? vec2(0.42, -0.06) : vec2(0.12, 0.0);
    float zoom = wide ? 0.8 : 1.2;
    vec2 q = (uv - seat) * zoom;
    vec3 rgb = vec3(0.0);
    float code = 32.0;

    // Cloud and bolt, far left, only while it lasts.
    float bx = (wide ? -0.95 : -0.55) + 0.4 * hash1(st.y + 5.0);
    float cloud = fbm(uv * vec2(1.3, 2.3) + vec2(u_time * 0.02, st.y * 7.0));
    float roof = roofs(uv.x);
    float halo = exp(-abs(uv.x - bx) * 1.5) * smoothstep(-0.9, 0.9, uv.y);
    if (uv.y > roof) {
        float l = flash * halo * smoothstep(0.25, 0.7, cloud) * 0.7;
        if (l > 0.03) {
            rgb = p_storm * l;
            l *= 0.8 + 0.4 * hash2(floor(uv / cs));
            code = l < 0.1 ? 46.0 : l < 0.2 ? 126.0 : l < 0.34 ? 115.0 : 83.0;
        }
        float y0 = floor(uv.y / 0.11);
        vec2 a = vec2(bx + bend(y0, st.y), y0 * 0.11);
        vec2 b = vec2(bx + bend(y0 + 1.0, st.y), (y0 + 1.0) * 0.11);
        vec2 c = b + vec2(0.16 * sign(b.x - a.x), -0.13);
        float hold = smoothstep(0.0, 0.12, st.x) * exp(-st.x * 1.8);
        if (hold > max(0.04, rgb.g) && on_line(uv, a, b)) {
            rgb = mix(p_storm, vec3(1.0), 0.5) * hold;
            code = line_code(uv, a, b);
        } else if (hold * 0.6 > max(0.04, rgb.g) && mod(y0, 4.0) < 0.5 && on_line(uv, b, c)) {
            rgb = p_storm * hold * 0.6;
            code = line_code(uv, b, c);
        }
    }
    // The town below: a pencil line of roofs and spires.
    if (abs(uv.y - roof) < 0.14) {
        vec2 a = vec2(uv.x - cs.x, roofs(uv.x - cs.x));
        vec2 b = vec2(uv.x + cs.x, roofs(uv.x + cs.x));
        if (on_line(uv, a, vec2(uv.x, roof)) || on_line(uv, vec2(uv.x, roof), b)) {
            rgb = p_storm * (0.15 + flash * halo * 0.7);
            code = line_code(uv, a, b);
        }
    }

    // Her. Most cells miss her and the ledge by far, and never start a ray.
    vec3 ro = vec3(0.0, 0.12, 3.4);
    vec3 rd = normalize(vec3(q.x, q.y - 0.05, -2.75));
    mat2 yaw = rot(0.5);
    bool hit = false;
    float miss = 1.0; // how closely the ray passed, in units of its length
    vec3 p = vec3(0.0);
    if ((abs(q.x - 0.13) < 0.8 && abs(q.y - 0.07) < 0.6) || (q.x > -0.38 && q.y < -0.2)) {
        float t = 2.2;
        for (int i = 0; i < 44; i++) {
            p = ro + rd * t;
            p.xz = yaw * p.xz;
            float d = scene(p);
            if (d < 0.005) { hit = true; break; }
            miss = min(miss, d / t);
            t += d * 0.88;
            if (t > 5.4) break;
        }
    }
    if (!hit && miss < 0.0065) {
        // Cloud light catches the wet outline all the way round her.
        rgb = p_storm * (0.24 + 0.4 * flash) * exp(min(q.y + 0.5, 0.0) * 1.3);
        code = rgb.g < 0.05 ? 32.0 : 58.0;
    }
    if (hit) {
        vec2 e = vec2(0.006, -0.006);
        vec3 n = normalize(e.xyy * scene(p + e.xyy) + e.yyx * scene(p + e.yyx) + e.yxy * scene(p + e.yxy) + e.xxx * scene(p + e.xxx));
        // Weathered stone, with a film of water running down over it.
        float film = noise(vec2(p.x * 11.0 + p.z * 9.0, p.y * 7.0 + u_time * 1.6));
        n = normalize(n + 0.3 * (vec3(noise(p.xy * 15.0), noise(p.yz * 15.0 + 9.0), noise(p.zx * 15.0 + 4.0)) - 0.5) + vec3(0.35 * (film - 0.5), 0.0, 0.0));
        vec3 v = -rd;
        v.xz = yaw * v.xz;
        vec3 l = normalize(vec3(bx - seat.x, 0.95, 0.75));
        l.xz = yaw * l.xz;
        // Between strikes the cloud behind her gives a steady cold edge, so she never quite goes.
        vec3 back = normalize(vec3(-0.75, 0.8, -0.35));
        back.xz = yaw * back.xz;
        bool block = ledge(p) < 0.012;
        float rim = pow(1.0 - max(dot(n, v), 0.0), 2.2);
        float edge = max(dot(n, back), 0.0);
        float gleam = pow(max(dot(n, normalize(back + v)), 0.0), 14.0) * smoothstep(0.45, 0.8, film);
        float strike_light = flash * (0.95 * max(dot(n, l), 0.0) + 0.7 * pow(max(dot(n, normalize(l + v)), 0.0), 30.0) + 0.08);
        float level = block ? strike_light * 0.6 + 0.17 * edge + 0.1 * rim + 0.3 * gleam
                            : strike_light + 0.5 * edge * edge + 0.34 * rim + 0.05 * (1.0 + n.y) + 0.6 * gleam;
        // The buttress goes down into the dark.
        level *= exp(min(p.y + 0.62, 0.0) * 1.1);
        vec3 stone = mix(vec3(0.62, 0.68, 0.76), vec3(0.44, 0.54, 0.54), noise(p.xy * 5.0));
        rgb = stone * p_storm * min(level, 1.0) * 1.7;
        code = level < 0.05 ? 32.0 : level < 0.09 ? 46.0 : level < 0.16 ? 58.0 : level < 0.28 ? 37.0 : level < 0.48 ? 56.0 : level < 0.75 ? 38.0 : 77.0;
        // Drops burst where they land.
        vec2 id = floor(uv / cs);
        float beat = u_time * 5.0 + hash2(id) * 7.0;
        if (n.y > 0.6 && hash2(id + floor(beat) * 17.0) < 0.09 * p_rain) {
            float fresh = 1.0 - fract(beat);
            rgb = mix(p_water, vec3(1.0), 0.3) * (0.3 + 0.5 * fresh + 0.4 * flash);
            code = fresh > 0.6 ? 34.0 : fresh > 0.3 ? 39.0 : 46.0;
        }
        // Water runs down her in beads.
        float drip = fract(hash1(id.x) * 9.0 + u_time * (0.4 + 0.5 * hash1(id.x + 7.0)) + uv.y * 1.3);
        if (drip < 0.07 && n.y < 0.6 && level > 0.05 && hash1(id.x + 3.0) > 0.45) {
            rgb = p_water * (0.35 + 1.2 * level);
            code = 39.0;
        }
        if (max(rgb.r, max(rgb.g, rgb.b)) < 0.05) code = 32.0;
    }

    // One wet spark in the socket of her eye.
    vec3 eye = vec3(-0.45, 0.4, 0.1);
    eye.xz = eye.xz * yaw;
    vec2 look = ((eye.xy - ro.xy) / (ro.z - eye.z) * 2.75 + vec2(0.0, 0.05)) / zoom + seat;
    if (floor(uv / cs + 0.01) == floor(look / cs)) {
        rgb = mix(p_storm, vec3(1.0), 0.4) * (0.62 + 0.2 * sin(u_time * 0.5));
        code = 111.0;
    }

    // The spout: out of her throat, over the jaw, then a falling curve that breaks up.
    vec3 m = vec3(-0.53, 0.262, 0.0);
    m.xz = m.xz * yaw;
    vec2 mouth = ((m.xy - ro.xy) / (ro.z - m.z) * 2.75 + vec2(0.0, 0.05)) / zoom + seat;
    vec2 s = mouth - uv;
    if (s.x > -cs.x * 2.0 && s.y > -cs.y * 0.2) {
        float drop = max(s.y, 0.0005);
        float path = 0.46 * sqrt(drop) * (1.0 - 0.32 * smoothstep(0.0, 1.2, drop)) - p_wind * 0.06 * drop;
        // Divided by the slope, or the flat part at the lip would be thinner than a character.
        float off = (s.x - path) / (0.014 + 0.05 * drop) / sqrt(1.0 + min(0.053 / drop, 6.0));
        float gap = noise(vec2(off * 2.0 + 5.0, drop * 7.0 / (0.6 + drop) - u_time * 5.0));
        if (abs(off) < 1.0 && gap > (0.18 + 0.5 * drop * abs(off) + 0.12 * drop) * smoothstep(0.05, 0.3, drop)) {
            rgb = mix(p_water, vec3(0.9, 0.96, 1.0), 0.5 * gap) * (0.62 + 0.8 * flash + 0.45 * gap) * exp(-drop * 0.35);
            code = drop < 0.05 ? 126.0 : drop < 0.12 ? 47.0 : gap > 0.72 ? 58.0 : gap > 0.5 ? 124.0 : gap > 0.34 ? 33.0 : 39.0;
        }
    }

    // Rain in front of everything: three depths.
    for (int k = 0; k < 3; k++) {
        float f = float(k);
        float lean = p_wind * (0.25 + 0.1 * f);
        float x = floor((uv.x - uv.y * lean) / cs.x);
        float y = uv.y / (0.9 + 0.5 * f) + u_time * (1.5 + 0.7 * f) + hash2(vec2(x, f * 13.0)) * 31.0;
        float here = hash2(vec2(x + f * 91.0, floor(y)));
        float l = (0.2 + 0.1 * f) * (1.0 + 2.0 * flash);
        if (here < p_rain * (0.17 - 0.045 * f) && fract(y) < 0.035 + 0.04 * f && max(rgb.r, max(rgb.g, rgb.b)) < l * 1.3) {
            rgb = p_water * l;
            code = k == 0 ? 39.0 : abs(lean) < 0.1 ? 124.0 : lean > 0.0 ? 47.0 : 92.0;
        }
    }
    return vec4(rgb, code);
}
