// Row 0: lamp position and velocity. Row 1: moths, position and velocity. Row 2: heading.
vec4 state(int x, int y) {
    float dt = min(u_dt, 0.05);
    vec4 lamp = mem(0, 0);
    bool born = mem(1, 0).x > 0.5;
    vec2 goal = abs(u_pointer.x) < 8.0 ? u_pointer : lamp_home() + vec2(0.035 * sin(u_time * 0.7), 0.0);
    if (!born) lamp = vec4(lamp_home(), 0.0, 0.0);
    vec2 v = lamp.zw + ((goal - lamp.xy) * 34.0 - lamp.zw * 6.5) * dt;
    vec2 at = lamp.xy + v * dt;
    if (y == 0) {
        if (x == 0) return vec4(at, v);
        if (x == 1) return vec4(1.0);
    }
    if ((y == 1 || y == 2) && x < MOTHS) {
        float i = float(x);
        float a = hash1(i) * 6.2831853;
        vec4 m = mem(x, 1);
        if (!born) m = vec4(at + vec2(cos(a), sin(a)) * (0.3 + 0.4 * hash1(i + 3.0)), vec2(-sin(a), cos(a)) * 0.4);
        // On three screens in a row they use the width.
        vec2 to = (at - m.xy) / vec2(clamp(view().x / 1.8, 1.0, 2.4), 1.0);
        float d = max(length(to), 0.001);
        to /= d;
        // Keep the light on one side: that is all a moth ever wanted, and why it circles.
        float side = hash1(i + 5.0) > 0.5 ? 1.0 : -1.0;
        float ring = 0.3 + 0.55 * hash1(i + 7.0) + 0.12 * sin(u_time * (0.3 + 0.5 * hash1(i + 9.0)) + i);
        // Now and then one gives in and flies straight at the bulb.
        if (sin(u_time * 0.53 + i * 2.4) > 0.975) ring = 0.07;
        vec2 push = to * (d - ring) * 5.0 + vec2(-to.y, to.x) * side * 1.35;
        push += (vec2(noise(vec2(u_time * 2.6, i * 9.0)), noise(vec2(i * 9.0, u_time * 2.6 + 40.0))) - 0.5) * 5.5;
        push -= to * 1.1 * exp(-d * 24.0) * 14.0;
        // Room for each other's wings.
        for (int k = 0; k < MOTHS; k++) {
            vec2 gap = m.xy - mem(k, 1).xy;
            float near = length(gap);
            if (k != x && near > 0.0) push += gap / near * 9.0 * smoothstep(1.1 * (span(x) + span(k)), 0.0, near);
        }
        vec2 mv = m.zw + (push * p_frenzy - m.zw * 2.1) * dt;
        float speed = length(mv);
        mv *= min(1.0, 1.15 * p_frenzy / max(speed, 0.001));
        if (y == 1) return vec4(m.xy + mv * dt, mv);
        // Bodies turn slower than they slide.
        float want = atan(mv.y, mv.x);
        float now = born ? mem(x, 2).x : want;
        float off = mod(want - now + 9.424778, 6.2831853) - 3.1415927;
        return vec4(now + off * (1.0 - exp(-dt * 6.0)), 0.0, 0.0, 0.0);
    }
    return vec4(0.0);
}
