// 0..63, 0..59: the water, see common.glsl
// i, 60: a drop: place, full radius, age. i, 61: its paint
// 30, 60: number of drops fallen so far, seconds since the last, 1 once set
// 31, 60: pointer, and how long it has been there
vec4 state(int x, int y) {
    vec4 old = mem(x, y), clock = mem(30, 60);
    bool born = clock.z > 0.5;
    if (y < 60) {
        if (!born) return vec4(0.0);
        vec2 uv = (vec2(float(x) / 63.0, float(y) / 59.0) * 2.0 - 1.0) * view() * 1.06;
        vec4 w = water(uv - old.zw * u_dt);
        vec2 v = w.zw * exp(-u_dt * 1.1);
        // The water is never quite still.
        float t = u_time * 0.05;
        vec2 drift = vec2(noise(uv * 1.3 + vec2(0.0, 0.6) + t) - noise(uv * 1.3 - vec2(0.0, 0.6) + t),
                          noise(uv * 1.3 - vec2(0.6, 0.0) + t) - noise(uv * 1.3 + vec2(0.6, 0.0) + t));
        v += drift * 0.05 * u_dt;
        vec4 last = mem(31, 60);
        if (has_pointer() && last.z > 0.05) {
            vec2 u = (u_pointer - last.xy) / max(u_dt, 0.001);
            u *= min(1.0, 2.4 / max(length(u), 0.001));
            vec2 r = uv - mix(last.xy, u_pointer, 0.5);
            const float s2 = 0.13 * 0.13;
            float g = exp(-dot(r, r) / (2.0 * s2)), turn = u.x * r.y - u.y * r.x;
            v = mix(v, u - turn * vec2(r.y, -r.x) / s2, g * 0.55);
        }
        vec2 edge = smoothstep(vec2(1.0), vec2(0.8), abs(uv) / (view() * 1.06));
        v *= edge.x * edge.y;
        return vec4((w.xy - v * u_dt) * exp(-u_dt * p_settle * 0.12), v);
    }
    if (y == 60 && x == 31) return has_pointer() ? vec4(u_pointer, min(old.z + u_dt, 9.0), 0.0) : vec4(0.0);

    bool click = u_click_age < u_dt, due = clock.y * p_pace > FALL;
    if (y == 60 && x == 30) {
        if (!born) return vec4(float(DROPS), 0.0, 1.0, 0.0);
        return click || due ? vec4(clock.x + 1.0, 0.0, 1.0, 0.0) : vec4(clock.x, clock.y + u_dt, 1.0, 0.0);
    }
    if (x >= DROPS || y > 61) return vec4(0.0);
    int turn = int(clock.x) % DROPS;
    float n = born ? clock.x : float(x);
    bool mine = !born || ((click || due) && x == turn);
    if (!mine) return y == 60 ? vec4(old.xyz, old.w + u_dt) : old;
    float h = hash1(n * 0.317 + 2.1);
    if (y == 61) {
        bool plain = !click && hash1(n * 0.713 + 5.3) < p_gall;
        return vec4(plain ? -1.0 : floor(hash1(n * 0.533 + 1.7) * 5.0), floor(hash1(n * 0.271 + 9.1) * 4.0) + 1.0, floor(hash1(n * 0.977 + 4.4) * 3.0), n);
    }
    vec2 at = (vec2(fract(n * 0.7549 + 0.31), fract(n * 0.5698 + 0.12)) * 2.0 - 1.0) * view() * 0.92;
    if (born && click) at = u_click + water(u_click).xy;
    return vec4(at, click && born ? 0.42 : mix(0.26, 0.62, h), born ? 0.0 : 9.0);
}
