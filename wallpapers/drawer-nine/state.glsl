// i, 0: place and speed. i, 1: heading, beat of the wings, 1 in the air, seconds at rest
// i, 2: which resting place, 1 once set
// 0, 3: pointer, how long it has been still, 1 when there is one
vec2 bed(int i, float turn) {
    // The R2 sequence: any few places in a row lie well apart.
    float n = float(i) + turn * float(COUNT) + 1799.0;
    vec2 p = fract(vec2(0.7548777, 0.5698403) * n + vec2(0.13, 0.41)) * 2.0 - 1.0;
    p *= view() - vec2(0.16, 0.20);
    // On a tall screen the room is kept below.
    if (view().x < view().y) p.y = mix(p.y, view().y * 0.36 + p.y * 0.58, p_side);
    else p.x = mix(p.x, view().x * 0.42 + p.x * 0.56, p_side);
    return p;
}

vec4 state(int x, int y) {
    vec4 old = mem(x, y);
    if (y == 3 && x == 0) {
        if (!has_pointer()) return vec4(0.0);
        float still = old.w > 0.5 && length(u_pointer - old.xy) < 0.01 ? old.z + u_dt : 0.0;
        return vec4(still > 0.0 ? old.xy : u_pointer, still, 1.0);
    }
    if (x >= COUNT || y > 2) return vec4(0.0);
    vec4 body = mem(x, 0), wing = mem(x, 1), plan = mem(x, 2), hand = mem(0, 3);
    float me = float(x);
    if (plan.y < 0.5) {
        if (y == 0) return vec4(bed(x, 0.0), 0.0, 0.0);
        if (y == 1) return vec4((hash1(me * 1.9) - 0.5) * 1.5, hash1(me) * 6.28, 0.0, hash1(me * 5.1) * 9.0);
        return vec4(0.0, 1.0, 0.0, 0.0);
    }
    bool click = u_click_age < u_dt;
    bool lured = hand.w > 0.5 && hand.z < 3.5 && u_click_age > 2.5;
    if (y == 2) {
        bool leave = wing.w > (12.0 + 40.0 * hash1(me + plan.x * 2.3)) / max(p_restless, 0.01);
        return vec4(leave || click ? mod(plan.x + 1.0, 64.0) : plan.x, 1.0, 0.0, 0.0);
    }
    vec2 to = bed(x, plan.x);
    if (lured) {
        float a = u_time * (0.55 + 0.35 * hash1(me * 2.7)) * (hash1(me * 7.3) > 0.5 ? 1.0 : -1.0) + me * 2.4;
        to = hand.xy + (0.24 + 0.42 * hash1(me * 4.9)) * vec2(cos(a) * 1.25, sin(a));
    }
    vec2 gap = to - body.xy;
    float d = length(gap);
    bool fly = wing.z > 0.4 ? d > 0.035 || length(body.zw) > 0.25 : d > 0.14;
    if (y == 0) {
        if (!fly) return vec4(body.xy + gap * (1.0 - exp(-u_dt * 5.0)) * wing.z, body.zw * exp(-u_dt * 9.0));
        // Butterflies never fly straight.
        vec2 stray = vec2(noise(vec2(u_time * 1.9, me * 7.0)), noise(vec2(me * 5.0, u_time * 2.1))) - 0.5;
        vec2 push = gap * 5.5 * min(1.0, 0.5 / max(d, 0.01)) + stray * 7.0 * smoothstep(0.03, 0.3, d);
        for (int j = 0; j < COUNT; j++) {
            vec2 r = body.xy - mem(j, 0).xy;
            if (j != x) push += r * 3.2 * exp(-dot(r, r) * 22.0) / 0.2;
        }
        vec2 v = body.zw + push * u_dt;
        if (click) v += normalize(body.xy - u_click + 0.001) * 2.4 * exp(-length(body.xy - u_click) * 1.4);
        v *= exp(-u_dt * mix(4.5, 1.7, smoothstep(0.05, 0.35, d)));
        v *= min(1.0, 1.9 / max(length(v), 0.001));
        return vec4(body.xy + v * u_dt, v);
    }
    float speed = length(body.zw);
    float want = speed > 0.12 ? atan(-body.z, body.w) : wing.x;
    float turn = mod(want - wing.x + 3.14159, 6.28318) - 3.14159;
    float up = clamp(wing.z + (fly ? 5.0 : -1.8) * u_dt, 0.0, 1.0);
    float beat = mix(0.55 + 0.5 * hash1(me * 8.8), 17.0 + 7.0 * hash1(me * 6.1) + speed * 3.0, up * up);
    return vec4(wing.x + turn * (1.0 - exp(-u_dt * 5.0)), mod(wing.y + beat * u_dt, 6.28318), up, fly ? 0.0 : wing.w + u_dt);
}
