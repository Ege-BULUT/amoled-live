const float BIG = 0.66; // length of an ant

// A place on an ant (x forward, y away from the bark, 1 = her length) to the scene.
struct Pose { vec2 foot; vec2 along; vec2 away; };
vec2 place(Pose o, vec2 a) { return o.foot + (o.along * a.x + o.away * a.y) * BIG; }

float drawn(vec2 at, Pose o, vec2 a, vec2 b) {
    vec2 p = to_screen(place(o, a));
    vec2 q = to_screen(place(o, b));
    return on_line(at, p, q) ? line_code(at, p, q) : 32.0;
}
float oval(vec2 q, vec2 c, vec2 r, float turn) { return length((rot(-turn) * (q - c)) / r); }

// Six legs in two tripods: front and hind of one side step with the middle of the other.
// The step follows the way walked, so a planted foot stays where it is.
float legs(vec2 at, Pose o, vec2 q, float way, float near, float bob) {
    if (q.y > 0.4 || q.x < -0.5 || q.x > 0.55) return 32.0;
    const float STEP = 0.19;
    for (int i = 0; i < 3; i++) {
        float n = float(i) - 1.0; // -1 hind, 0 middle, 1 front
        float turn = fract(way / BIG / (2.0 * STEP) + 0.5 * mod(float(i) + near, 2.0));
        float swing = clamp(turn * 2.0 - 1.0, 0.0, 1.0);
        float reach = turn < 0.5 ? 0.5 - 2.0 * turn : swing * swing * (3.0 - 2.0 * swing) - 0.5;
        float lift = sin(swing * 3.14159);
        vec2 hip = vec2(0.045 + 0.05 * n, 0.24 + bob);
        vec2 foot = vec2(0.06 + 0.31 * n + 0.05 * (0.5 - near) + STEP * reach, 0.01 + 0.07 * lift);
        vec2 knee = i == 0 ? vec2(mix(hip.x, foot.x, 0.42), 0.345) : i == 1 ? vec2(mix(hip.x, foot.x, 0.6) + 0.05, 0.16) : vec2(mix(hip.x, foot.x, 0.56), 0.2);
        knee.y += 0.03 * lift;
        float c = drawn(at, o, hip, knee);
        if (c == 32.0) c = drawn(at, o, knee, foot);
        if (c != 32.0) return c;
    }
    return 32.0;
}

vec4 ant(vec2 at, Pose o, vec2 q, float way, float wait, float seed, float laden) {
    vec3 skin = mix(vec3(0.9, 0.3, 0.1), vec3(0.78, 0.4, 0.16), hash1(seed + 4.0));
    float bob = 0.006 * sin(way * 50.0);

    // Feelers: elbowed, always asking. Faster when she has been stopped.
    if (q.x > 0.2 && q.y > 0.2) {
        float ask = u_time * (2.6 + 0.9 * wait) + seed * 3.0;
        for (int i = 0; i < 2; i++) {
            float f = float(i);
            vec2 root = vec2(0.31, 0.35 + bob);
            vec2 elbow = root + vec2(0.05 + 0.04 * f, 0.1 - 0.05 * f + 0.012 * sin(ask));
            vec2 tip = elbow + vec2(0.13, -0.03 - 0.05 * f + 0.04 * sin(ask * 1.2 + f * 1.9));
            float c = drawn(at, o, root, elbow);
            if (c == 32.0) c = drawn(at, o, elbow, tip);
            if (c != 32.0) return vec4(skin * (1.25 - 0.45 * f), c);
        }
        float jaw = drawn(at, o, vec2(0.33, 0.25 + bob), vec2(0.4, 0.225 + 0.04 * laden + bob));
        if (jaw != 32.0) return vec4(skin * 1.2, jaw);
    }
    float leg = legs(at, o, q, way, 1.0, bob);
    if (leg != 32.0) return vec4(skin * 1.1 + vec3(0.1, 0.09, 0.05), leg);

    // Head, thorax, two beads of a waist, gaster. Lit from above.
    vec2 b = q - vec2(0.0, bob);
    vec2 mid = vec2(0.25, 0.3);
    float tall = 0.085;
    float part = oval(b, mid, vec2(0.082, tall), 0.0);
    float d = oval(b, vec2(0.04, 0.268), vec2(0.112, 0.055), 0.22);
    if (d < part) { part = d; mid = vec2(0.04, 0.268); tall = 0.06; }
    d = min(oval(b, vec2(-0.105, 0.236), vec2(0.021, 0.034), 0.0), oval(b, vec2(-0.152, 0.238), vec2(0.022, 0.04), 0.0));
    if (d < part) { part = d; mid = vec2(-0.13, 0.238); tall = 0.04; }
    // Egg shaped, the tip pointing back.
    vec2 g = rot(-0.16) * (b - vec2(-0.335, 0.268));
    d = length(g / vec2(0.152, 0.112 * (1.0 + 1.6 * clamp(g.x, -0.15, 0.1))));
    bool gaster = d < part;
    if (gaster) { part = d; mid = vec2(-0.335, 0.268); tall = 0.112; }
    if (part < 1.0) {
        if (abs(b.x - 0.285) < 0.011 && abs(b.y - 0.318) < 0.014) return vec4(vec3(1.0, 0.86, 0.6), 48.0);
        float up = (b.y - mid.y) / tall;
        float l = 0.4 + 0.42 * up + 0.3 * (1.0 - part);
        if (gaster && fract((g.x + 0.2) * 13.0) < 0.22) l *= 0.45; // bands
        l = clamp(l, 0.1, 1.0);
        return vec4(skin * (0.12 + 0.95 * l) + vec3(0.3, 0.22, 0.12) * smoothstep(0.7, 1.0, l), l > 0.72 ? 64.0 : l > 0.45 ? 35.0 : l > 0.25 ? 37.0 : 58.0);
    }
    // Thorns on her back.
    if (q.y > 0.28 && q.x < 0.16 && q.x > -0.1) {
        float thorn = drawn(at, o, vec2(-0.02, 0.29 + bob), vec2(-0.055, 0.35 + bob));
        if (thorn == 32.0) thorn = drawn(at, o, vec2(0.08, 0.32 + bob), vec2(0.055, 0.38 + bob));
        if (thorn != 32.0) return vec4(skin * 0.9, thorn);
    }
    leg = legs(at, o, q, way, 0.0, bob);
    if (leg != 32.0) return vec4(skin * 0.5, leg);
    return vec4(0.0, 0.0, 0.0, 32.0);
}

// A direction inside a turned leaf to the character that follows it on screen.
float vein(Pose o, float turned, vec2 d) {
    d = transpose(rot(turned)) * d;
    return stroke(to_screen(o.along * d.x + o.away * d.y));
}

// The piece she carries: grown on one side, cut out in bites on the other. Or a whole petal.
vec4 piece(vec2 q, Pose o, float way, float who) {
    float seed = who * 3.7 + 5.0;
    float sway = 0.08 * sin(way * 25.0 + seed) + 0.05 * sin(u_time * 1.3 + seed * 5.0);
    float lean = -0.44 + 0.34 * (hash1(seed + 6.0) - 0.5) + sway;
    vec2 r = rot(lean) * (q - vec2(0.385, 0.262));
    float size = 0.3 + 0.06 * hash1(seed + 8.0);
    if (r.y < -0.02 || r.y > size * 2.3 || abs(r.x) > size * 1.5) return vec4(0.0, 0.0, 0.0, 32.0);
    bool petal = fract(who * 0.618 + 0.37) < p_petals;
    float side = r.x < 0.0 ? -1.0 : 1.0;
    float d;     // distance to the edge, positive inside
    float rib;   // position across the nearest side vein, 0..1
    vec2 grain;
    float y = r.y / size;
    if (petal) {
        // Broad at the top, notched, narrow where she holds it. Veins fan out from there.
        float half_wide = 0.98 * size * pow(clamp(y * 0.62, 0.0, 1.0), 0.62) * sqrt(max(1.0 - pow(y / 2.02, 5.0), 0.0));
        d = min(half_wide - abs(r.x), (2.0 * size - 0.13 * exp(-r.x * r.x * 260.0) + 0.012 * sin(r.x * 60.0)) - r.y);
        float a = atan(r.x, r.y + 0.03);
        rib = fract(a * 4.6 + 0.5);
        grain = vec2(sin(a), cos(a));
    } else {
        // Pointed oval, toothed; three round bites are missing where it was cut.
        float half_wide = 0.8 * size * pow(max(sin(clamp(y / 2.15, 0.0, 1.0) * 3.14159), 0.0), 0.7);
        half_wide += 0.014 * (fract(y * 5.0) - 0.5);
        d = half_wide - abs(r.x + 0.03 * sin(y * 2.0));
        float cut = hash1(seed + 9.0) < 0.5 ? -1.0 : 1.0;
        for (int i = 0; i < 3; i++) {
            float n = float(i);
            d = min(d, length(r - vec2(cut * size * (0.86 - 0.12 * n * n + 0.2 * n), size * (0.72 + 0.6 * n))) - size * 0.36);
        }
        rib = fract((r.y - abs(r.x) * 0.9) / 0.105);
        grain = vec2(side, 0.95);
    }
    if (d < 0.0) return vec4(0.0, 0.0, 0.0, 32.0);

    float k = fract(who * 0.4142 + 0.2);
    vec3 rgb;
    if (petal) rgb = k < 0.4 ? p_bloom : k < 0.64 ? vec3(1.0, 0.4, 0.03) : k < 0.84 ? vec3(1.0, 0.78, 0.06) : vec3(0.68, 0.24, 1.0);
    else rgb = k < 0.45 ? p_leaf : k < 0.75 ? p_leaf * 0.75 + vec3(0.3, 0.17, 0.0) : p_leaf * vec3(0.35, 0.8, 0.9) + vec3(0.0, 0.0, 0.2);
    // It bends in the draught: one half catches the light, the other turns from it.
    float light = 0.66 + 0.2 * side * cos(sway * 9.0) + 0.16 * (y - 1.0);
    if (d < 0.02) return vec4(min(rgb * 1.1 + 0.05, vec3(1.0)), 56.0);
    if (!petal && abs(r.x + 0.03 * sin(y * 2.0)) < 0.013) return vec4(rgb * 0.7 + 0.32, vein(o, lean, vec2(0.0, 1.0)));
    if (rib < 0.2) return vec4(rgb * (light + 0.12) + 0.1, vein(o, lean, grain));
    if (petal) rgb = mix(rgb, vec3(1.0, 0.9, 0.55), 0.4 * smoothstep(0.75, 0.1, y));
    return vec4(rgb * max(light, 0.55), light > 0.7 ? 35.0 : 37.0);
}

// What is left of the leaves under the branch, after the ants have been at them.
vec4 foliage(vec2 p) {
    float slot = floor(p.x / 1.24);
    float seed = slot * 5.3 + 2.0;
    float x = (slot + 0.5 + 0.15 * (hash1(seed) - 0.5)) * 1.24;
    float lean = 0.66 * (hash1(seed + 1.0) - 0.5) + 0.05 * sin(u_time * 0.7 + seed);
    vec2 r = rot(lean) * (p - vec2(x, middle(x) - thick(x)));
    float len = 0.62 + 0.2 * hash1(seed + 2.0);
    float y = -r.y / len;
    vec4 none = vec4(0.0, 0.0, 0.0, 32.0);
    if (y < 0.0 || y > 1.0 || abs(r.x) > 0.3) return none;
    Pose o;
    o.foot = vec2(0.0);
    o.along = vec2(1.0, 0.0);
    o.away = vec2(0.0, 1.0);
    if (y < 0.16) return abs(r.x) < cell_size().x * 0.7 ? vec4(p_leaf * 0.3, vein(o, lean, vec2(0.0, 1.0))) : none;
    float u = (y - 0.16) / 0.84;
    float half_wide = 0.21 * pow(sin(pow(u, 0.75) * 3.14159), 0.8) + 0.008 * (fract(u * 9.0) - 0.5);
    float d = half_wide - abs(r.x);
    float side = r.x < 0.0 ? -1.0 : 1.0;
    float cut = hash1(seed + 3.0) < 0.5 ? -1.0 : 1.0;
    for (int i = 0; i < 4; i++) {
        float n = float(i);
        vec2 at = vec2(cut * (0.2 - 0.05 * n * hash1(seed + 5.0)), -len * (0.45 + 0.15 * n));
        d = min(d, length(r - at) - 0.075 - 0.03 * hash1(seed + n));
    }
    if (d < 0.0) return none;
    if (d < 0.013) return vec4(p_leaf * 0.42, 46.0 + 12.0 * step(0.5, fract(u * 20.0)));
    if (abs(r.x) < 0.009) return vec4(p_leaf * 0.5, vein(o, lean, vec2(0.0, 1.0)));
    if (fract((-r.y + abs(r.x) * 0.8) / 0.09) < 0.2) return vec4(p_leaf * 0.36, vein(o, lean, vec2(side, -0.8)));
    return vec4(p_leaf * (side * cut > 0.0 ? 0.13 : 0.19), 58.0);
}

vec4 cell(vec2 uv) {
    vec2 p = to_scene(uv);
    vec2 cs = cell_size();
    float half_wide = thick(p.x);
    float off = p.y - middle(p.x);

    // Above or below the bark decides the lane.
    float side = off > 0.0 ? 1.0 : -1.0;
    int lane = off > 0.0 ? 0 : 1;
    float height = abs(off) - half_wide;
    float whole = ring();
    vec4 none = vec4(0.0, 0.0, 0.0, 32.0);

    if (height > -0.03 && height < (lane == 0 ? 0.72 : 0.36)) {
        float here = side * p.x + whole * 0.5;
        vec4 two = mem(int(clamp(here / whole * 64.0, 0.0, 63.0)), 2 + lane);
        vec4 behind = none;
        for (int i = 0; i < 2; i++) {
            float way = i == 0 ? two.x : two.z;
            float who = i == 0 ? two.y : two.w;
            float x = side * (way - whole * 0.5);
            if (who < 0.0 || abs(p.x - x) > 0.44) continue;
            Pose o;
            vec2 t = normalize(vec2(1.0, slope(x)));
            o.foot = vec2(x, middle(x) + side * thick(x));
            o.along = t * side;
            o.away = vec2(-t.y, t.x) * side;
            vec2 q = vec2(dot(p - o.foot, o.along), dot(p - o.foot, o.away)) / BIG;
            if (q.y < 0.52) {
                vec4 body = ant(uv, o, q, way, mem(int(who), lane).z, who * 3.7 + float(lane) * 131.0, lane == 0 ? 1.0 : 0.0);
                if (body.a != 32.0) return body;
            }
            if (lane == 0 && behind.a == 32.0) behind = piece(q, o, way, who);
        }
        if (behind.a != 32.0) return behind;
    }

    if (height < 0.0) {
        // Bark: long fibres, lighter on top, moss along the upper edge, a knot here and there.
        float up = off / half_wide;
        vec3 bark = vec3(0.62, 0.4, 0.22);
        float fibre = noise(vec2(p.x * 6.0, off * 70.0));
        if (height > -cs.y * 1.05 && up > 0.0) {
            float tuft = hash2(floor(p / cs));
            return vec4(mix(bark, p_leaf, 0.45) * (0.45 + 0.35 * tuft), tuft > 0.66 ? 34.0 : tuft > 0.33 ? 119.0 : 42.0);
        }
        vec2 k = vec2(fract(p.x / 1.7 + 0.2) * 1.7 - 0.85, off - 0.01) * vec2(0.55, 1.0);
        float ring_at = length(k);
        if (ring_at < 0.045) return ring_at < 0.014 ? vec4(bark * 0.7, 64.0) : vec4(bark * 0.55, k.x < 0.0 ? 40.0 : 41.0);
        float light = 0.36 + 0.3 * up + 0.4 * (fibre - 0.5);
        if (light < 0.07) return none;
        return vec4(bark * light, fibre > 0.68 ? 61.0 : fibre > 0.45 ? 126.0 : fibre > 0.3 ? 45.0 : 46.0);
    }
    return lane == 1 && height < 0.95 ? foliage(p) : none;
}
