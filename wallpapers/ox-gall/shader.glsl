vec3 paint(float i) {
    i = mod(i, 5.0);
    return i < 0.5 ? p_red : i < 1.5 ? p_blue : i < 2.5 ? p_ochre : i < 3.5 ? p_green : p_white;
}

vec3 wallpaper(vec2 uv) {
    float bank = 1.0;
    if (p_clear > 0.01) { // one drop of plain gall that stays
        bool tall = view().x < view().y;
        vec2 at = tall ? vec2(0.0, 0.1 - view().y) : vec2(0.35 - view().x, -0.42), to = (uv - at) / vec2(1.25, 1.0);
        float r = p_clear * (1.0 + 0.16 * (noise(normalize(to + 1e-4) * 1.6 + u_time * 0.08) - 0.5)), d = length(to);
        if (d < r) return vec3(0.0);
        bank = smoothstep(1.015, 1.09, d / r); // the paint is squeezed too thin to see here
        uv = at + to * sqrt(1.0 - r * r / (d * d)) * vec2(1.25, 1.0);
    }
    vec2 q = uv + water(uv).xy;
    // No drop on water is quite round.
    q += 0.10 * (vec2(noise(q * 1.9), noise(q * 1.9 + 31.0)) - 0.5) + 0.022 * (vec2(noise(q * 6.5 + 7.0), noise(q * 6.5 + 53.0)) - 0.5);
    vec4 clock = mem(30, 60);
    int newest = int(clock.x) - 1 + DROPS;
    float f = 2.0, size = 0.0, hair = 1.0;
    vec4 kind = vec4(-1.0);
    // Walk back in time: every drop pushed what lay there before it outward.
    for (int k = 0; k < DROPS; k++) {
        int i = (newest - k) % DROPS;
        vec4 drop = mem(i, 60);
        float r = drop.z * (1.0 - exp(-drop.w * 1.7));
        // The oldest one gives its room back while the next is on its way.
        if (k == DROPS - 1) r *= smoothstep(FALL, FALL * 0.3, clock.y * p_pace);
        vec2 to = q - drop.xy;
        float d = length(to);
        hair = min(hair, abs(d - r));
        if (d < r) {
            f = d / r;
            size = drop.z;
            kind = mem(i, 61);
            break;
        }
        q = drop.xy + to * sqrt(max(1.0 - r * r / (d * d), 0.0));
    }
    // Paint and plain gall fell in turn, so each drop is a set of rings, thinner towards the rim.
    float rings = floor(size * 30.0) + kind.y;
    float at = f * f * rings, fine = clamp(fwidth(at), 0.0001, 1.0);
    if (kind.x < 0.0) return vec3(0.0);
    float n = floor(at), in_ring = at - n;
    float width = 0.36 + 0.44 * hash1(n * 1.31 + kind.w * 0.77);
    // Dense where the ring was pushed, thin on the side it came from.
    float ink = (n < 0.5 ? 1.0 : smoothstep(0.0, max(fine, 0.03), in_ring)) * smoothstep(width, width - max(fine, width * 0.85), in_ring);
    ink = mix(ink, width * 0.55, smoothstep(0.55, 1.0, fine));
    ink *= smoothstep(0.0015, 0.006, hair) * bank;
    float pick = hash1(n * 2.17 + kind.w * 1.93);
    vec3 a = paint(kind.x), b = paint(kind.x + kind.y);
    vec3 c = pick > 0.86 ? p_white : pick > 0.55 ? b : a;
    c = mix(c, c * c, 0.7);
    float grain = 0.82 + 0.36 * noise(q * 95.0 + kind.w);
    return max(c * ink * grain * 1.25 - 0.012, 0.0);
}
