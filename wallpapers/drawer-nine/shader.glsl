const vec2 PLATE = vec2(560.0, 490.0);

vec4 plate(int kind, vec2 p) { // p: -1 to 1 across, up is towards the head
    p.y /= PLATE.y / PLATE.x;
    if (abs(p.x) > 0.995 || abs(p.y) > 0.99) return vec4(0.0);
    float k = max(view().x, view().y * PLATE.x / PLATE.y);
    return layer(kind, p * vec2(k, k * PLATE.y / PLATE.x));
}

vec3 wallpaper(vec2 uv) {
    vec3 c = vec3(0.0);
    vec4 hand = mem(0, 3);
    for (int i = 0; i < COUNT; i++) {
        vec4 body = mem(i, 0), wing = mem(i, 1);
        float up = wing.z, size = size_of(i) * (1.0 + 0.10 * up);
        vec2 p = uv - body.xy;
        if (dot(p, p) > size * size * 1.9) continue;
        p = transpose(rot(wing.x)) * p / size;
        // Up and down with each beat, against the wings.
        float a = mix(0.42 + 0.40 * sin(wing.y), 0.32 + 0.98 * sin(wing.y), up);
        p.y += 0.035 * up * cos(wing.y);
        // A wing is flat and turns on the body: narrower from above, larger as it comes nearer.
        const float HINGE = 0.045;
        float s = sign(p.x), out_x = max(abs(p.x) - HINGE, 0.0), ca = max(cos(a), 0.06), sa = sin(a);
        float along = out_x / ca;
        along = out_x / (ca * (1.0 + 0.30 * along * sa));
        float near = 1.0 + 0.30 * along * sa;
        vec2 q = out_x > 0.0 ? vec2(s * (HINGE + along), p.y / mix(1.0, near, smoothstep(0.0, 0.3, along))) : p;
        vec4 t = plate(kind_of(i), q);
        if (t.a < 0.01) continue;
        vec3 n = out_x > 0.0 ? vec3(-s * sa, 0.0, ca) : vec3(0.0, 0.0, 1.0);
        n.xy = rot(wing.x) * n.xy;
        vec3 l = hand.w > 0.5 ? vec3(hand.xy - uv, 0.55) : vec3(-0.5 + 0.7 * sin(u_time * 0.13), 0.6, 0.75);
        l = normalize(l);
        float lamp = 0.42 + 0.80 * max(dot(n, l), 0.0);
        // Scales are stacked like shingles: the colour moves with the angle.
        float gleam = pow(max(dot(n, normalize(l + vec3(0.0, 0.0, 1.0))), 0.0), 9.0);
        float hue = dot(n.xy, l.xy) * 0.9 * p_shimmer;
        vec3 w = t.rgb;
        float bright = max(w.r, max(w.g, w.b)), sat = (bright - min(w.r, min(w.g, w.b))) / (bright + 0.02);
        w = mix(w, clamp(hue > 0.0 ? w.brg : w.gbr, 0.0, 1.0) * 0.85 + w * 0.15, min(abs(hue), 0.45) * sat * smoothstep(0.15, 0.5, bright));
        w = w * (0.72 * lamp + 1.15 * gleam * sat * p_shimmer * bright + 0.25 * gleam);
        w = w * w * 0.45 + w * 0.80;
        c = mix(c, w / (1.0 + 0.32 * w), t.a);
    }
    return max(c - 0.006, 0.0);
}
