// Great helm, ray marched once per character.
float helm(vec3 p) {
    float h = p.y;
    // Narrower at the crown, straight at the cheeks, drawn in under the jaw.
    float r = 0.62 - 0.13 * smoothstep(0.1, 0.95, h) - 0.07 * smoothstep(-0.35, -1.0, h);
    float ridge = 0.045 * exp(-p.x * p.x * 14.0) * step(0.0, p.z);
    float shell = length(vec2(p.x, p.z * 0.84)) - r - ridge;
    float body = max(shell, max(h - 0.86, -h - 0.98)) * 0.8;
    // Raised cross: one bar down the face, one along the eyes, both bevelled.
    float bar = smoothstep(0.1, 0.05, abs(p.x)) * smoothstep(0.84, 0.78, h);
    float brow = smoothstep(0.125, 0.085, abs(h - 0.24));
    float d = body;
    if (p.z > 0.0) d -= 0.024 * max(bar, brow);
    // Eye slit, split by the bar.
    float slit = max(abs(h - 0.24) - 0.032, max(abs(p.x) - 0.42, 0.072 - abs(p.x)));
    if (p.z > 0.0) d = max(d, -max(slit, -shell - 0.2));
    return d;
}
float material(vec3 p) {
    if (p.z <= 0.0) return 0.0;
    return (abs(p.x) < 0.07 || abs(p.y - 0.24) < 0.105) ? 1.0 : 0.0;
}

// Old sword cuts: x is how close to the middle of one, y tells its two lips apart.
vec2 scar(vec2 p, vec2 a, vec2 b) {
    vec2 d = b - a;
    float along = clamp(dot(p - a, d) / dot(d, d), 0.0, 1.0);
    float side = (d.x * (p.y - a.y) - d.y * (p.x - a.x)) / length(d);
    float width = 0.017 * (1.0 - pow(abs(along * 2.0 - 1.0), 3.0));
    return vec2(length(p - a - d * along) < width ? 1.0 : 0.0, side);
}

vec4 cell(vec2 uv) {
    // Off to one side on a wide screen, centred on a phone. Too close to fit either.
    vec2 q = (uv - vec2(view().x > 1.2 ? 0.62 : 0.0, -0.04)) * (view().x > 1.2 ? 1.0 : 0.74);
    vec3 ro = vec3(0.0, 0.0, 3.0);
    vec3 rd = normalize(vec3(q * 0.98, -2.6));
    float a = 0.55 * sin(u_time * p_turn_speed) - 0.42;
    mat2 spin = rot(a);

    vec2 torch = vec2(1.35 * sin(u_time * 0.31), 0.5 + 0.3 * sin(u_time * 0.47));
    if (abs(u_pointer.x) < 8.0) torch = (u_pointer - vec2(view().x > 1.2 ? 0.62 : 0.0, 0.0)) * 1.25;
    float flicker = 0.86 + 0.14 * noise(vec2(u_time * 9.0, 2.0));

    float t = 1.6;
    bool hit = false;
    for (int i = 0; i < 72; i++) {
        vec3 p = ro + rd * t;
        p.xz = spin * p.xz;
        float d = helm(p);
        if (d < 0.003) { hit = true; break; }
        t += d;
        if (t > 4.6) break;
    }
    if (!hit) return vec4(0.0, 0.0, 0.0, 32.0);

    vec3 w = ro + rd * t;
    vec3 p = w;
    p.xz = spin * p.xz;
    vec2 e = vec2(0.006, 0.0);
    vec3 n = normalize(vec3(helm(p + e.xyy) - helm(p - e.xyy), helm(p + e.yxy) - helm(p - e.yxy), helm(p + e.yyx) - helm(p - e.yyx)));
    // Hammer marks, so the plate does not look poured.
    n = normalize(n + 0.16 * (vec3(noise(p.xy * 13.0), noise(p.yz * 13.0 + 7.0), noise(p.zx * 13.0 + 3.0)) - 0.5));

    vec3 light = vec3(torch, 1.7);
    light.xz = spin * light.xz;
    vec3 eye = ro;
    eye.xz = spin * eye.xz;
    vec3 l = light - p;
    float fall = 1.0 / (0.35 + 0.55 * dot(l, l));
    l = normalize(l);
    vec3 v = normalize(eye - p);
    float diff = max(dot(n, l) * 0.82 + 0.18, 0.0);
    float spec = pow(max(dot(n, normalize(l + v)), 0.0), 26.0);
    float brass = material(p);

    // Inside the slit there is nothing to light.
    float deep = length(vec2(p.x, p.z * 0.84));
    bool hollow = p.z > 0.0 && abs(p.y - 0.24) < 0.034 && deep < 0.55;
    if (hollow) {
        float blink = step(0.05, abs(sin(u_time * 0.37))) * step(0.4, sin(u_time * 0.19) + 0.7);
        float look = 0.03 * sin(u_time * 0.8);
        float pupil = min(abs(p.x - 0.2 - look), abs(p.x + 0.2 - look));
        if (p_eyes && pupil < 0.035) return vec4(vec3(1.0, 0.32, 0.12) * blink * 0.8, blink > 0.5 ? 111.0 : 32.0);
        return vec4(0.0, 0.0, 0.0, 32.0);
    }
    // Breathing holes on the right cheek only, as on real helms.
    vec2 hole = vec2(p.x - 0.25, p.y + 0.32);
    vec2 id = floor(hole / 0.085 + 0.5);
    if (p.z > 0.0 && abs(id.x) < 1.5 && abs(id.y) < 2.5 && length(hole - id * 0.085) < 0.024) {
        return vec4(p_torch * 0.12, 46.0);
    }

    vec2 cut = scar(p.xy, vec2(-0.47, 0.06), vec2(-0.17, -0.3));
    vec2 crown = scar(p.xy, vec2(0.12, 0.7), vec2(0.4, 0.45));
    if (crown.x > cut.x) cut = crown;
    bool cleft = p.z > 0.0 && brass < 0.5 && cut.x > 0.5;

    vec3 metal = mix(vec3(0.62, 0.68, 0.78), p_brass, brass);
    float tone = (1.05 * diff + 0.35 * spec) * fall * flicker * 1.7;
    // The upper lip of a cut is in shadow, the lower one turns to the light.
    if (cleft) tone *= cut.y > 0.0 ? 0.25 : 1.7;
    vec3 rgb = metal * p_torch * tone + p_torch * spec * fall * 0.28;
    rgb = 1.0 - exp(-rgb * 1.25); // rolls off like film, so the plate never burns out
    // A trace of cold sky on the far edge keeps the outline readable.
    float rim = pow(1.0 - max(dot(n, v), 0.0), 3.0);
    rgb += vec3(0.16, 0.24, 0.4) * rim;
    float level = max(rgb.r, max(rgb.g, rgb.b));
    if (level < 0.035) return vec4(0.0, 0.0, 0.0, 32.0);
    vec2 rivet = vec2(abs(p.x) - 0.045, mod(p.y, 0.2) - 0.1);
    // Brushed plate and chased brass wear different characters.
    float code = level < 0.07 ? 46.0 : level < 0.14 ? 58.0 : level < 0.24 ? 45.0 : level < 0.36 ? 61.0 : level < 0.5 ? 43.0 : level < 0.66 ? 42.0 : level < 0.82 ? 37.0 : 35.0;
    if (brass > 0.5) code = level < 0.12 ? 58.0 : level < 0.3 ? 120.0 : level < 0.55 ? 88.0 : 36.0;
    if (brass > 0.5 && length(rivet) < 0.02) code = 79.0;
    if (cleft) code = 92.0;
    // Plate stays below full white, so the brass is always the brightest thing.
    return vec4(rgb * mix(1.12, 1.42, brass) + 0.03, code);
}
