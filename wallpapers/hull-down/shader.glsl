float box(vec3 p, vec3 b, float r) {
    vec3 d = abs(p) - b + r;
    return length(max(d, vec3(0.0))) + min(max(d.x, max(d.y, d.z)), 0.0) - r;
}
float ground(vec2 p) {
    // Level behind, a spoil bank in front of the hull, then falling away to us.
    float bank = 0.36 * exp(-pow((p.y - 1.8) * 1.9, 2.0)) * (0.8 + 0.4 * sin(p.x * 1.5 + 1.6));
    return -0.46 + bank - 0.32 * max(p.y - 2.1, 0.0) + 0.2 * (noise(p * 1.9 + 4.0) - 0.5) + 0.05 * (noise(p * 7.0) - 0.5);
}
// x: distance, y: 1 plate, 2 gun, 3 tracks, 4 earth
vec2 tank(vec3 p, vec4 gun, float recoil) {
    vec3 world = p;
    float s = sin(gun.x);
    float c = cos(gun.x);
    vec3 q = vec3(p.x * c - p.z * s, p.y, p.x * s + p.z * c);
    // Turret: a cast shell, flattened above and below, with a bustle behind.
    vec3 t = q - vec3(0.0, 0.36, -0.06);
    float shell = (length(t / vec3(0.66, 0.46, 0.78)) - 1.0) * 0.42;
    shell = max(shell, max(t.y - 0.25, -t.y - 0.2));
    shell = smin(shell, box(t - vec3(0.0, 0.02, -0.62), vec3(0.4, 0.15, 0.24), 0.05), 0.06);
    float cupola = max(length(q.xz - vec2(-0.23, -0.2)) - 0.165, abs(q.y - 0.65) - 0.075);
    float hatch = max(length(q.xz - vec2(0.24, -0.16)) - 0.14, abs(q.y - 0.605) - 0.025);
    float d = min(shell, min(cupola, hatch));
    vec2 best = vec2(d, 1.0);
    // Gun, elevated about its trunnion.
    float es = sin(gun.y);
    float ec = cos(gun.y);
    vec3 g = vec3(q.x, (q.y - 0.36) * ec - q.z * es, (q.y - 0.36) * es + q.z * ec);
    float mantlet = box(g - vec3(0.0, 0.0, 0.6), vec3(0.25, 0.17, 0.12), 0.06);
    g.z += recoil;
    float tube = max(length(g.xy) - 0.066 - 0.018 * step(g.z, 1.3), max(0.5 - g.z, g.z - 2.5));
    float brake = max(length(g.xy) - 0.112, abs(g.z - 2.42) - 0.12);
    float barrel = min(tube, brake);
    if (min(barrel, mantlet) < best.x) best = vec2(min(barrel, mantlet), barrel < mantlet ? 2.0 : 1.0);
    // Hull, slewed to the left. Its deck and the top run of the tracks show.
    p.xz = vec2(world.x * 0.79 + world.z * 0.61, -world.x * 0.61 + world.z * 0.79);
    float hull = max(box(p - vec3(0.0, -0.13, -0.25), vec3(0.74, 0.24, 1.35), 0.04), dot(p - vec3(0.0, 0.1, 0.78), vec3(0.0, 0.64, 0.77)));
    vec3 m = vec3(abs(p.x), p.y, p.z);
    float track = box(m - vec3(0.92, -0.2, -0.2), vec3(0.19, 0.24, 1.4), 0.12);
    if (hull < best.x) best = vec2(hull, 1.0);
    if (track < best.x) best = vec2(track, 3.0);
    return best;
}
vec2 scene(vec3 p, vec4 gun, float recoil) {
    float g = (p.y - ground(p.xz)) * 0.7;
    // Skip the machine where only earth is near.
    float hull = length(p - vec3(0.0, 0.1, 0.2)) - 2.45;
    if (hull > 0.3) return g < hull ? vec2(g, 4.0) : vec2(hull, 1.0);
    vec2 t = tank(p, gun, recoil);
    return t.x < g ? t : vec2(g, 4.0);
}
float plate(float l) {
    if (l < 0.1) return 46.0;
    if (l < 0.2) return 45.0;
    if (l < 0.34) return 61.0;
    if (l < 0.5) return 73.0;
    if (l < 0.72) return 72.0;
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

    // Tracer: leaves the muzzle, shrinks, is gone in under a second.
    if (age < 0.8) {
        vec2 end = shot.zw + (shot.zw - mouth) * 0.6;
        float k = 1.0 - exp(-age * 5.0);
        vec2 head = mix(mouth, end, k);
        vec2 tail = mix(mouth, end, max(k - 0.16, 0.0));
        if (on_line(uv, tail, head)) return vec4(vec3(1.0, 0.74, 0.4) * (1.0 - age), length(uv - head) < 0.03 ? 42.0 : line_code(uv, tail, head));
    }
    // Fire ball: brief, ragged, eight characters across.
    vec2 aim = normalize(mouth - project(TRUNNION) + 0.0001);
    vec2 b = uv - mouth;
    b = vec2(dot(b, aim), dot(b, vec2(-aim.y, aim.x)));
    // One long tongue forwards, two short ones from the muzzle brake.
    float burst = min(length(vec2(b.x > 0.0 ? b.x * 0.5 : b.x * 2.0, b.y * 1.7)), length(vec2(b.x * 1.8 + abs(b.y) * 0.6, b.y * 0.75)));
    if (flash > 0.08 && burst < 0.17 * (0.5 + flash) * (0.6 + 0.8 * noise(uv * 26.0 + age * 9.0))) {
        return vec4(vec3(1.0, 0.8, 0.5) * min(0.35 + flash, 1.0), burst < 0.05 ? 64.0 : burst < 0.09 ? 42.0 : 39.0);
    }

    vec3 rd = ray(uv);
    float t = 1.6;
    vec2 hit = vec2(1.0, 0.0);
    for (int i = 0; i < 64; i++) {
        hit = scene(EYE + rd * t, gun, recoil);
        if (hit.x < 0.004 * t) break;
        t += hit.x;
        if (t > 11.0) break;
    }
    float flick = 0.78 + 0.3 * noise(vec2(u_time * 6.0, 1.0)) + 0.12 * noise(vec2(u_time * 17.0, 5.0));
    vec3 blaze = vec3(-2.6, 0.9, 4.3);
    vec3 rgb = vec3(0.0);
    float code = 32.0;

    if (t < 11.0 && hit.x < 0.05) {
        vec3 p = EYE + rd * t;
        vec2 e = vec2(0.008, 0.0);
        vec3 n = normalize(vec3(scene(p + e.xyy, gun, recoil).x - scene(p - e.xyy, gun, recoil).x, scene(p + e.yxy, gun, recoil).x - scene(p - e.yxy, gun, recoil).x, scene(p + e.yyx, gun, recoil).x - scene(p - e.yyx, gun, recoil).x));
        vec3 l = blaze - p;
        float far = length(l);
        l /= far;
        // Long shadows: walk back towards the fire.
        float shade = 1.0;
        float s = 0.06;
        for (int i = 0; i < 14; i++) {
            float d = scene(p + n * 0.03 + l * s, gun, recoil).x;
            shade = min(shade, 7.0 * d / s);
            s += clamp(d, 0.05, 0.4);
            if (shade < 0.02 || s > far) break;
        }
        shade = clamp(shade, 0.0, 1.0);
        float warm = (max(dot(n, l), 0.0) * 1.25 + 0.7 * pow(max(dot(n, normalize(l - rd)), 0.0), 18.0)) * shade * flick * 24.0 / (7.0 + far * far * 0.5);
        vec3 m = muzzle - p;
        float white = flash * max(dot(n, normalize(m)) * 0.8 + 0.2, 0.0) * 7.0 / (0.6 + dot(m, m));
        bool earth = hit.y > 3.5;
        vec3 body = earth ? vec3(0.5, 0.42, 0.34) : hit.y > 2.5 ? vec3(0.5, 0.46, 0.42) : mix(p_paint, vec3(0.8), 0.25);
        float edge = pow(1.0 - max(dot(n, -rd), 0.0), 3.0);
        rgb = body * (p_fire * warm + vec3(1.0, 0.82, 0.6) * white) + vec3(0.05, 0.07, 0.11) * (earth ? 0.2 : hit.y > 2.5 ? 0.25 + edge : 0.45 + edge * 2.6);
        // Bare earth near the fire would outshine the machine.
        if (earth) rgb = rgb * exp(-max(p.z - 1.9, 0.0) * 1.1) / (1.0 + 1.1 * max(rgb.r, rgb.g));
        float level = max(rgb.r, max(rgb.g, rgb.b));
        if (earth) {
            float r = hash2(h + 3.0);
            code = r > 0.35 + level * 2.6 ? 32.0 : r < 0.06 ? 34.0 : level > 0.5 ? 37.0 : level > 0.3 ? 59.0 : level > 0.16 ? 58.0 : r < 0.3 ? 44.0 : 46.0;
            // Grass along the crest.
            float blow = sin(u_time * 1.3 + p.x * 5.0) * 0.5 + 0.5;
            if (abs(p.z - 1.75) < 0.22 && hash2(vec2(h.x, 7.0)) > 0.45) code = blow > 0.6 ? 47.0 : blow > 0.25 ? 124.0 : 92.0;
        } else if (hit.y > 2.5) {
            // Road wheels between the runs of track.
            vec2 w = vec2(mod(-p.x * 0.61 + p.z * 0.79 + 0.2, 0.44) - 0.22, p.y + 0.24);
            float wheel = length(w);
            code = wheel < 0.07 ? 111.0 : wheel < 0.15 ? 58.0 : wheel < 0.21 ? 79.0 : 37.0;
            if (wheel < 0.21 && wheel > 0.15) rgb *= 1.7;
        } else if (hit.y > 1.5) {
            vec2 a = project(TRUNNION);
            code = level > 0.45 ? 61.0 : line_code(uv, a, mouth);
        } else {
            code = plate(level);
            // Weld seams and bolts.
            if (hash2(floor(p.xy * 11.0) + 2.0) > 0.93) code = 111.0;
        }
        if (level < 0.028) code = 32.0;
    } else {
        // The land behind exists only for the length of the flash.
        float x = (uv.x - shift().x) * zoom();
        float line = shift().y + 0.02 + 0.05 * noise(vec2(x * 2.0, 1.0)) + 0.11 * noise(vec2(x * 9.0, 4.0)) * noise(vec2(x * 1.3, 8.0)) * 2.0;
        // One roofless farmhouse.
        float farm = x + 1.55;
        if (abs(farm) < 0.2) line = max(line, shift().y + 0.2 - (farm > 0.05 ? 0.09 * step(0.5, fract(farm * 16.0)) : 0.0) + 0.1 * step(abs(farm + 0.13), 0.035));
        if (uv.y < line && uv.y > shift().y - 0.12) {
            float lit = flash * 1.3 * exp(-abs(uv.x - mouth.x) * 0.9) + 0.05 * flick * smoothstep(0.4, -1.8, x);
            bool pane = abs(farm) < 0.2 && abs(fract(farm * 9.0) - 0.5) < 0.2 && fract((uv.y - shift().y) * 9.0) > 0.55;
            rgb = mix(vec3(0.75, 0.7, 0.62), p_fire, 0.3) * lit;
            code = lit < 0.02 || pane ? 32.0 : abs(farm) < 0.2 ? 35.0 : uv.y > line - cs.y * 1.5 ? 94.0 : hash2(h) > 0.5 ? 89.0 : 124.0;
        }
        // Sparks blowing in from the left.
        vec2 w = vec2(uv.x + view().x, uv.y + 0.25);
        vec2 blown = h - floor(vec2(u_time * 0.21, u_time * 0.12) / cs);
        vec2 drift = floor(blown / 3.0);
        float ember = hash2(drift + 40.0);
        float reach = exp(-w.x * 1.7) * smoothstep(-0.1, 0.15, w.y);
        if (ember > 0.93 && mod(blown.x, 3.0) == 1.0 && mod(blown.y, 3.0) == 1.0 && reach > 0.03) {
            rgb = p_fire * min(reach * 2.2, 1.0) * (0.6 + 0.4 * sin(u_time * 9.0 + ember * 99.0));
            code = ember > 0.97 ? 42.0 : 46.0;
        }
    }
    // Gun smoke hangs, then leans downwind.
    if (age < 5.0) {
        vec2 puff = uv - mouth - vec2(0.1, 0.035) * age - dir.xy * 0.12 * (1.0 - exp(-age * 3.0));
        float size = 0.07 + 0.17 * (1.0 - exp(-age * 0.9));
        float dens = (1.0 - length(puff * vec2(0.8, 1.25)) / size) + 0.9 * (fbm(uv * 8.0 - vec2(u_time * 0.35, 0.0)) - 0.5);
        dens *= smoothstep(5.0, 1.0, age) * smoothstep(0.05, 0.3, age);
        if (dens > 0.12) {
            rgb = mix(rgb, p_fire * 0.5 + 0.12, min(dens * 1.2, 0.85)) * (0.5 + 0.5 * flick) + vec3(0.6, 0.5, 0.4) * flash;
            code = dens > 0.5 ? 56.0 : dens > 0.3 ? 111.0 : puff.x < 0.0 ? 40.0 : 41.0;
        }
    }
    return vec4(rgb, code);
}
