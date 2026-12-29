vec3 to_hull(vec3 p) { return vec3(p.x * 0.79 + p.z * 0.61, p.y, p.z * 0.79 - p.x * 0.61); }
vec3 to_turret(vec3 p, float a) { return vec3(p.x * cos(a) - p.z * sin(a), p.y, p.x * sin(a) + p.z * cos(a)); }

// Level behind, a spoil bank in front of the hull, then falling away to us.
float ground(vec2 p) {
    float b = (p.y - 1.8) * 1.9;
    return -0.46 + 0.36 * exp(-b * b) * (0.72 + 0.46 * sin(p.x * 1.5 + 1.6)) - 0.32 * max(p.y - 2.1, 0.0)
        + 0.035 * sin(p.x * 3.1 + p.y * 2.0) + 0.025 * sin(p.y * 6.0 - p.x * 4.3);
}
// x: distance, y: 1 turret, 2 gun, 3 track, 4 hull, 5 what is stowed on it
vec2 tank(vec3 p, vec4 gun, float recoil) {
    vec3 q = to_turret(p, gun.x) - vec3(0.0, 0.36, 0.0);
    // Turret: welded from flat plates that all lean inwards.
    vec3 t = vec3(abs(q.x), q.y, q.z);
    float shell = max(t.y - 0.25, -t.y - 0.2);
    shell = max(shell, dot(t, vec3(0.94, 0.34, 0.0)) - 0.55);
    shell = max(shell, dot(t, vec3(0.6, 0.3, 0.742)) - 0.68);
    shell = max(shell, dot(t, vec3(0.0, 0.32, 0.947)) - 0.62);
    shell = max(shell, dot(t, vec3(0.42, 0.2, -0.885)) - 0.76);
    float cupola = max(length(q.xz - vec2(-0.2, -0.14)) - 0.17, abs(q.y - 0.3) - 0.085);
    vec2 best = vec2(min(shell, cupola), 1.0);
    // Gun, elevated about its trunnion.
    float es = sin(gun.y);
    float ec = cos(gun.y);
    vec3 g = vec3(q.x, q.y * ec - q.z * es, q.y * es + q.z * ec);
    float mantlet = max(length(g.yz - vec2(0.0, 0.52)) - 0.2, abs(g.x) - 0.3);
    mantlet = min(mantlet, max(length(g.xy) - 0.12, abs(g.z - 0.76) - 0.14));
    g.z += recoil;
    float bore = length(g.xy);
    float barrel = min(max(bore - 0.062 - 0.02 * step(g.z, 1.3), max(0.5 - g.z, g.z - 2.5)),
        max(bore - 0.112 + 0.045 * step(abs(g.z - 2.41), 0.035), abs(g.z - 2.4) - 0.14));
    float d = min(barrel, mantlet);
    if (d < best.x) best = vec2(d, barrel < mantlet ? 2.0 : 1.0);
    // Hull, slewed to the left. Its deck and its right-hand track show.
    vec3 h = to_hull(p);
    vec3 b = abs(h - vec3(0.0, -0.13, -0.25)) - vec3(0.74, 0.24, 1.35);
    d = max(max(b.x, max(b.y, b.z)), max(dot(h.yz, vec2(0.64, 0.77)) - 0.665, dot(h.yz, vec2(-0.6, 0.8)) - 0.98));
    if (d < best.x) best = vec2(d, 4.0);
    vec3 m = vec3(abs(h.x) - 0.92, h.y + 0.2, max(abs(h.z + 0.2) - 1.16, 0.0));
    d = max(length(m.yz) - 0.24, abs(m.x) - 0.18);
    if (d < best.x) best = vec2(d, 3.0);
    // Mudguards, and a box and a rolled sheet for the crew's things.
    d = sd_box3(vec3(m.x - 0.01, h.y - 0.085, h.z + 0.12), vec3(0.22, 0.018, 1.4), 0.01);
    d = min(d, sd_box3(h - vec3(0.93, 0.17, -0.35), vec3(0.15, 0.08, 0.3), 0.02));
    d = min(d, sd_capsule(h, vec3(-0.5, 0.17, -1.35), vec3(0.6, 0.17, -1.35), 0.09));
    d = min(d, length(h - vec3(-0.86, 0.17, 0.98)) - 0.075);
    if (d < best.x) best = vec2(d, 5.0);
    return best;
}
float metal(float l) {
    if (l < 0.05) return 46.0;
    if (l < 0.11) return 58.0;
    if (l < 0.18) return 45.0;
    if (l < 0.27) return 61.0;
    if (l < 0.38) return 43.0;
    if (l < 0.52) return 120.0;
    if (l < 0.68) return 88.0;
    if (l < 0.85) return 35.0;
    return 77.0;
}

vec4 cell(vec2 uv) {
    vec4 gun = mem(0, 0);
    vec4 shot = mem(1, 0);
    vec2 cs = cell_size();
    float age = shot.x;
    float recoil = 0.34 * smoothstep(0.0, 0.05, age) * exp(-age * 3.2);
    float flash = p_flash * smoothstep(0.0, 0.06, age) * exp(-age * 3.6);
    vec3 dir = gun_dir(gun.xy);
    vec3 muzzle = TRUNNION + dir * 2.6;
    vec2 mouth = project(muzzle);
    vec2 h = floor(uv / cs);
    float flick = 0.78 + 0.3 * noise(vec2(u_time * 6.0, 1.0)) + 0.12 * noise(vec2(u_time * 17.0, 5.0));

    // Tracer: leaves the muzzle, shrinks, is gone in under a second.
    if (age < 0.8) {
        vec2 end = shot.zw + (shot.zw - mouth) * 0.6;
        float k = 1.0 - exp(-age * 5.0);
        vec2 head = mix(mouth, end, k);
        vec2 tail = mix(mouth, end, max(k - 0.16, 0.0));
        if (on_line(uv, tail, head)) return vec4(vec3(1.0, 0.74, 0.4) * (1.0 - age), length(uv - head) < 0.03 ? 42.0 : line_code(uv, tail, head));
    }
    // Fire ball: brief, ragged, eight characters across.
    if (flash > 0.08) {
        vec2 aim = normalize(mouth - project(TRUNNION) + 0.0001);
        vec2 b = uv - mouth;
        b = vec2(dot(b, aim), dot(b, vec2(-aim.y, aim.x)));
        // One long tongue forwards, two short ones from the muzzle brake.
        float burst = min(length(vec2(b.x > 0.0 ? b.x * 0.5 : b.x * 2.0, b.y * 1.7)), length(vec2(b.x * 1.8 + abs(b.y) * 0.6, b.y * 0.75)));
        if (burst < 0.17 * (0.5 + flash) * (0.6 + 0.8 * noise(uv * 26.0 + age * 9.0))) {
            return vec4(vec3(1.0, 0.8, 0.5) * min(0.35 + flash, 1.0), burst < 0.05 ? 64.0 : burst < 0.09 ? 42.0 : 39.0);
        }
    }

    // The wreck burns on the left edge. Three screens in a row are wide enough to see all of it.
    float base = shift().y;
    vec2 f = uv - vec2(max(-view().x - 0.02, -3.1), base);
    float glare = exp(-abs(f.x) * 0.85) * flick;
    vec3 rd = ray(uv);
    vec3 rgb = vec3(0.0);
    float code = 32.0;

    // Earth first, because the search for the tank can stop there.
    float t = 1.0;
    float d = 1.0;
    float low = 1.0;
    vec3 p = EYE;
    if (rd.y < 0.03) {
        for (int i = 0; i < 18; i++) {
            p = EYE + rd * t;
            d = p.y - ground(p.xz);
            if (d < 0.004 * t || p.z < 1.0) break;
            if (p.z < 2.1) low = min(low, d / t);
            t += d * 0.8;
        }
    }
    bool bank = p.z > 1.0 && d < 0.05;
    if (!bank) t = rd.y < -0.06 ? 0.88 / -rd.y : 20.0;
    // Grass along the crest, cut out against the machine.
    float blade = hash2(vec2(h.x, 7.0));
    if (!bank && low * LENS / zoom() < 0.06 * blade * blade) {
        float blow = sin(u_time * 1.3 + uv.x * 5.0 + blade * 2.0);
        return vec4(p_fire * (0.2 + 0.5 * glare), blow > 0.3 ? 47.0 : blow > -0.5 ? 124.0 : 92.0);
    }

    vec2 w = (uv - shift()) * zoom();
    bool body = abs(w.x) < 1.08 && w.y > -0.75 && w.y < 0.27;
    vec2 hit = vec2(1.0, 0.0);
    if (body || sd_seg(uv, project(TRUNNION), mouth) < 0.14 / zoom()) {
        float s = 2.5;
        float end = min(t, 7.4);
        for (int i = 0; i < 44; i++) {
            hit = tank(EYE + rd * s, gun, recoil);
            s += hit.x;
            if (hit.x < 0.003 * s || s > end) break;
        }
        if (s > end || hit.x > 0.03) hit.y = 0.0;
        else t = s;
    }

    if (hit.y > 0.5) {
        p = EYE + rd * t;
        vec2 e = vec2(1.0, -1.0) * 0.006;
        vec3 n = normalize(e.xyy * tank(p + e.xyy, gun, recoil).x + e.yyx * tank(p + e.yyx, gun, recoil).x + e.yxy * tank(p + e.yxy, gun, recoil).x + e.xxx * tank(p + e.xxx, gun, recoil).x);
        // Just under the surface an edge is nearer than the plate is: bare metal. Just above it, a corner is: dirt.
        float edge = smoothstep(0.25, 0.7, 1.0 + tank(p - n * 0.035, gun, recoil).x / 0.035);
        float open = clamp(tank(p + n * 0.1, gun, recoil).x / 0.1, 0.0, 1.0);
        vec3 l = vec3(-2.6, 0.9, 4.3) - p;
        float far = length(l);
        l /= far;
        float shade = 1.0;
        if (dot(n, l) > 0.0) {
            // Long shadows: walk back towards the fire.
            float s = 0.08;
            for (int i = 0; i < 9; i++) {
                d = tank(p + n * 0.03 + l * s, gun, recoil).x;
                shade = min(shade, 7.0 * d / s);
                s += clamp(d, 0.07, 0.5);
                if (shade < 0.02 || s > 2.6) break;
            }
            shade = clamp(shade, 0.0, 1.0);
        }
        vec3 q = to_turret(p, gun.x);
        vec3 c = to_hull(p);
        vec3 nh = to_hull(n);
        vec3 paint = hit.y > 2.5 && hit.y < 3.5 ? vec3(0.5, 0.46, 0.42) : mix(p_paint, vec3(0.8), 0.25);
        float grime = 0.45 + 0.8 * noise(vec2((c.x + c.z) * 13.0, p.y * 5.0)) + 0.25 * noise(p.xy * 40.0);
        float cut = 1.0; // what drawn details do to the light
        float mark = 0.0;
        if (hit.y > 3.5 && hit.y < 4.5 && nh.z > 0.4) {
            // Driver's flap, machine gun, and the tow cable looped between its hooks.
            float flap = sd_box(c.xy - vec2(0.34, -0.03), vec2(0.17, 0.075));
            float ball = length(c.xy - vec2(-0.33, -0.05));
            if (flap < 0.0) { cut = flap > -0.03 ? 1.5 : 0.7; if (abs(c.y + 0.02) < 0.017 && abs(c.x - 0.34) < 0.1) cut = 0.0; }
            else if (flap < 0.03) cut = 0.3;
            if (ball < 0.11) { cut = ball < 0.045 ? 0.25 : 1.5; mark = 79.0; }
            if (abs(c.y + 0.17 - 0.07 * cos(c.x * 5.0)) < 0.02 && ball > 0.13 && flap > 0.04) { cut = 1.6; mark = mod(h.x, 2.0) < 0.5 ? 37.0 : 83.0; }
        } else if (hit.y > 2.5 && hit.y < 3.5) {
            if (abs(nh.x) > 0.6) {
                // Road wheels: tyre, dish, hub. Dark between them, links above.
                vec2 o = vec2(mod(c.z + 0.2, 0.46) - 0.23, c.y + 0.22);
                float r = length(o);
                float loop = 0.24 - length(vec2(c.y + 0.2, max(abs(c.z + 0.2) - 1.16, 0.0)));
                cut = loop < 0.045 ? 1.4 : r > 0.2 ? 0.0 : r > 0.15 ? 1.5 : r > 0.1 ? 0.35 : r > 0.05 ? 0.9 : 1.7;
                mark = loop < 0.045 ? (fract(c.z * 9.0) < 0.3 ? 32.0 : 61.0) : r > 0.15 ? stroke(vec2(-o.y, -o.x * 0.61)) : r > 0.05 ? 58.0 : 79.0;
            } else {
                // Links, seen end on.
                float link = fract((abs(nh.y) > 0.75 ? c.z : c.y) * 11.0);
                cut = link < 0.35 ? 0.12 : abs(abs(c.x) - 0.92) < 0.045 ? 1.6 : 1.0;
                mark = link < 0.35 ? 95.0 : abs(abs(c.x) - 0.92) < 0.045 ? 72.0 : 61.0;
            }
        } else if (hit.y < 1.5) {
            // Vision slots around the cupola.
            vec3 nq = to_turret(n, gun.x);
            vec2 s = vec2(q.z + 0.12, q.y - 0.4);
            if (abs(nq.x) > 0.8 && q.y < 0.6) {
                // Spare links hung on the side, a rail above them, a weld at the corner.
                if (abs(s.x) < 0.27 && abs(s.y) < 0.075) {
                    float link = fract((s.x + 0.27) / 0.135);
                    cut = link < 0.16 ? 0.1 : abs(s.y) > 0.045 || link > 0.86 || link < 0.3 ? 1.7 : 0.7;
                    mark = link < 0.16 ? 32.0 : abs(s.y) > 0.045 ? 61.0 : link > 0.86 ? 93.0 : link < 0.3 ? 91.0 : 111.0;
                } else if (abs(s.x) < 0.3 && abs(s.y) < 0.1) cut = 0.35;
            }
            if (length(q.xz - vec2(-0.2, -0.14)) < 0.19 && abs(q.y - 0.67) < 0.03 && n.y < 0.6) cut = fract(atan(q.x + 0.2, q.z + 0.14) * 1.9) < 0.55 ? 0.1 : 1.3;
        }
        float warm = (max(dot(n, l) - 0.12, 0.0) * 1.08 + 0.6 * pow(max(dot(n, normalize(l - rd)), 0.0), 18.0)) * shade * flick * 22.0 / (7.0 + far * far * 0.5);
        // Moonlight from behind the right shoulder: enough to find the edges by.
        float cold = max(dot(n, vec3(0.83, 0.5, 0.24)), 0.0) * (hit.y > 2.5 && hit.y < 3.5 ? 0.6 : 0.34) + 0.02;
        vec3 z = muzzle - p;
        float white = flash * max(dot(n, normalize(z)) * 0.8 + 0.2, 0.0) * 7.0 / (0.6 + dot(z, z));
        float worn = (1.0 + edge * 0.9) * (0.35 + 0.65 * open) * cut;
        rgb = paint * (p_fire * warm * worn * grime + vec3(1.0, 0.82, 0.6) * white * cut + vec3(0.5, 0.72, 1.15) * cold * worn * (1.0 + edge * 1.2));
        float level = max(rgb.r, max(rgb.g, rgb.b));
        code = mark > 0.0 ? mark : metal(level);
        if (hit.y > 1.5 && hit.y < 2.5) {
            float run = stroke(mouth - project(TRUNNION));
            code = run != 45.0 ? run : level > 0.4 ? 61.0 : line_code(uv, project(TRUNNION), mouth);
            // Look down the bore when it points this way.
            float along = dot(p - TRUNNION, dir);
            if (along > 2.52 - recoil && length(p - TRUNNION - dir * along) < 0.07) return vec4(0.0, 0.0, 0.0, 32.0);
        }
        if (level < 0.02) code = 32.0;
    } else if (bank) {
        // Turned earth: clods that face the fire, and nothing where they do not.
        vec2 g = p.xz;
        float clod = noise(g * vec2(4.0, 6.0)) + 0.5 * noise(g * 11.0);
        float lean = clod - noise(g * vec2(4.0, 6.0) + vec2(0.7, 0.0)) - 0.5 * noise(g * 11.0 + vec2(1.1, 0.0));
        float level = max(glare, 0.3 * flick) * smoothstep(0.05, 0.6, lean) * exp(-max(p.z - 1.9, 0.0) * 0.8) + flash * 0.5 * exp(-length(uv - mouth) * 1.5);
        rgb = mix(p_fire, vec3(0.6, 0.5, 0.42), 0.35) * min(level, 0.6);
        code = level < 0.055 ? 32.0 : level < 0.1 ? 46.0 : level < 0.2 ? 44.0 : level < 0.35 ? 58.0 : 59.0;
    } else {
        // Behind it all, a tree line that shows only against the fire, and in the flash.
        float x = (uv.x - shift().x) * zoom();
        float line = base + 0.03 + 0.05 * noise(vec2(x * 2.0, 1.0)) + 0.035 * hash1(floor(h.x / 2.0)) + 0.2 * noise(vec2(x * 9.0, 4.0)) * noise(vec2(x * 1.3, 8.0));
        // One roofless farmhouse.
        float farm = x + 1.55;
        if (abs(farm) < 0.2) line = max(line, base + 0.2 - (farm > 0.05 ? 0.09 * step(0.5, fract(farm * 16.0)) : 0.0) + 0.1 * step(abs(farm + 0.13), 0.035));
        if (uv.y < line) {
            float lit = flash * 1.3 * exp(-abs(uv.x - mouth.x) * 0.9);
            bool pane = abs(farm) < 0.2 && abs(fract(farm * 9.0) - 0.5) < 0.2 && fract((uv.y - base) * 9.0) > 0.55;
            bool top = uv.y > line - cs.y * 1.2;
            lit *= smoothstep(base - 0.13, base, uv.y);
            if (top) lit += 0.5 * glare;
            rgb = mix(vec3(0.75, 0.7, 0.62), p_fire, 0.6) * lit;
            code = lit < 0.02 || pane ? 32.0 : top ? 94.0 : abs(farm) < 0.2 ? 35.0 : hash2(h) > 0.5 ? 89.0 : 124.0;
        } else {
            // Smoke, lit from underneath, leaning over us with the wind.
            float up = f.y + 0.03;
            float wide = 0.13 + 0.3 * up;
            float off = f.x - 0.3 * up - 0.16 * up * up;
            if (abs(off) < wide * 1.4) {
                vec2 s = vec2(off / wide * 1.1, up * 2.6 - u_time * 0.16);
                float roll = fbm(s * 1.9);
                float dens = roll * 1.7 - 0.45 - 0.6 * off * off / (wide * wide);
                float under = clamp((roll - fbm(s * 1.9 - vec2(0.2, 0.3))) * 3.5 + 0.35, 0.0, 1.0);
                float lit = under * dens * (1.1 + hash2(h)) * flick * exp(-up * 1.25);
                if (dens > 0.05 && lit > 0.02) {
                    rgb = mix(p_fire * vec3(0.9, 0.6, 0.5), p_fire, lit) * min(lit, 0.8);
                    code = lit > 0.5 ? 56.0 : lit > 0.3 ? 111.0 : lit > 0.13 ? (off < 0.0 ? 40.0 : 41.0) : lit > 0.06 ? 126.0 : 46.0;
                }
            }
            // Flames.
            float heat = 0.75 - 1.3 * up - f.x * f.x * 9.0;
            if (heat > -0.6) heat += 1.5 * (fbm(vec2(f.x * 8.0, up * 3.6 - u_time * 1.5)) - 0.45);
            if (heat > 0.12) {
                bool left = fbm(vec2(f.x * 8.0 + 0.15, up * 3.6 - u_time * 1.5)) > fbm(vec2(f.x * 8.0 - 0.15, up * 3.6 - u_time * 1.5));
                rgb = mix(p_fire * vec3(0.95, 0.75, 0.6), mix(p_fire, vec3(1.0, 0.92, 0.6), 0.65), smoothstep(0.15, 0.7, heat)) * min(0.45 + heat, 1.0);
                code = heat > 0.75 ? 64.0 : heat > 0.5 ? 37.0 : heat > 0.32 ? 42.0 : heat > 0.17 ? (left ? 40.0 : 41.0) : 94.0;
            }
            // Sparks blowing in from it.
            vec2 blown = h - floor(vec2(u_time * 0.21, u_time * 0.12) / cs);
            float ember = hash2(floor(blown / 3.0) + 40.0);
            float reach = exp(-abs(f.x) * 1.7) * smoothstep(-0.05, 0.1, f.y);
            if (ember > 0.93 && mod(blown.x, 3.0) == 1.0 && mod(blown.y, 3.0) == 1.0 && reach > 0.03) {
                rgb = p_fire * min(reach * 2.2, 1.0) * (0.6 + 0.4 * sin(u_time * 4.0 + ember * 99.0));
                code = ember > 0.97 ? 42.0 : 46.0;
            }
        }
    }
    // Gun smoke hangs, then leans downwind.
    if (age < 5.0) {
        vec2 puff = uv - mouth - vec2(0.1, 0.035) * age - dir.xy * 0.12 * (1.0 - exp(-age * 3.0));
        float size = 0.07 + 0.17 * (1.0 - exp(-age * 0.9));
        float dens = 1.0 - length(puff * vec2(0.8, 1.25)) / size;
        if (dens > -0.4) dens += 0.9 * (fbm(uv * 8.0 - vec2(u_time * 0.35, 0.0)) - 0.5);
        dens *= smoothstep(5.0, 1.0, age) * smoothstep(0.05, 0.3, age);
        if (dens > 0.12) {
            rgb = mix(rgb, p_fire * 0.5 + 0.12, min(dens * 1.2, 0.85)) * (0.5 + 0.5 * flick) + vec3(0.6, 0.5, 0.4) * flash;
            code = dens > 0.5 ? 56.0 : dens > 0.3 ? 111.0 : puff.x < 0.0 ? 40.0 : 41.0;
        }
    }
    return vec4(rgb, code);
}
