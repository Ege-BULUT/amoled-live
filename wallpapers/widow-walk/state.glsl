// Row 0: 0 = position, heading, born | 1 = target, weaving, idle seconds
//        2 = next thread slot, speed
// Row 1: spun threads, start and end. Row 2: 1 when a thread is finished.
// Row 3: feet, planted point and previous point. Row 4: step progress.
vec4 state(int x, int y) {
    vec4 body = mem(0, 0);
    vec4 goal = mem(1, 0);
    vec4 spin = mem(2, 0);
    bool born = body.w > 0.5;
    if (!born) {
        body = vec4(HUB + vec2(0.16, 0.12), 0.6, 0.0);
        goal = vec4(body.xy, 0.0, 0.0);
        spin = vec4(0.0);
    }

    bool clicked = u_click_age < u_dt;
    vec2 target = goal.xy;
    float idle = length(goal.xy - body.xy) < 0.02 ? goal.w + u_dt : 0.0; // counts from arrival
    if (clicked) {
        target = clamp(u_click, -view() * 0.97, view() * 0.97);
        idle = 0.0;
    } else if (p_wander && idle > 11.0) {
        float seed = floor(u_time);
        float a = hash1(seed) * TAU;
        target = HUB + vec2(cos(a), sin(a)) * (0.12 + 0.5 * hash1(seed + 9.0));
        idle = 0.0;
    }

    vec2 way = target - body.xy;
    float left = length(way);
    bool web = on_web(body.xy);
    // Already spun silk is as good as web.
    for (int i = 0; i < THREADS; i++) {
        vec4 s = mem(i, 1);
        if (mem(i, 2).x > 0.5 && sd_seg(body.xy, s.xy, s.zw) < 0.012 && sd_seg(target, s.xy, s.zw) < 0.05) web = true;
    }
    bool weaving = goal.z > 0.5;
    bool moving = left > 0.008;
    bool start = moving && !web && !weaving;
    bool stop = weaving && (web || !moving || clicked);

    // Turn first, then walk. Off the web she feels her way: step, wait, step.
    float want = atan(way.y, way.x);
    float off = mod(want - body.z + TAU * 1.5, TAU) - TAU * 0.5;
    float heading = body.z + (moving ? clamp(off, -2.6 * u_dt, 2.6 * u_dt) : 0.0);
    float careful = 0.085 * smoothstep(-0.35, 0.25, sin(u_time * 2.3));
    float top = (web ? 0.34 * (0.72 + 0.28 * sin(u_time * 5.0)) : careful) * p_pace;
    top *= smoothstep(1.3, 0.35, abs(off)) * smoothstep(0.0, 0.09, left + 0.012);
    float speed = moving ? mix(spin.y, top, 1.0 - exp(-u_dt * 7.0)) : 0.0;
    vec2 pos = body.xy + (moving ? way / left * min(speed * u_dt, left) : vec2(0.0));

    int slot = int(spin.x);
    if (y == 0) {
        if (x == 0) return vec4(pos, heading, 1.0);
        if (x == 1) return vec4(target, (weaving && !stop) || start ? 1.0 : 0.0, idle);
        if (x == 2) return vec4(stop ? mod(spin.x + 1.0, float(THREADS)) : spin.x, speed, 0.0, 0.0);
    }
    if (y == 1 && x < THREADS) {
        if (x == slot && start) return vec4(grip(body.xy - way / left * 0.03), pos);
        if (x == slot && weaving) return vec4(mem(x, 1).xy, pos);
        return mem(x, 1);
    }
    if (y == 2 && x < THREADS) {
        if (x == slot && start) return vec4(0.0);
        if (x == slot && stop) return vec4(1.0);
        return mem(x, 2);
    }
    if ((y == 3 || y == 4) && x < 8) {
        vec2 rest = body.xy + turn(leg_rest(x), heading);
        if (!born) return y == 3 ? vec4(grip(rest), grip(rest)) : vec4(1.0);
        vec4 foot = mem(x, 3);
        float along = mem(x, 4).x + u_dt * (5.0 + 14.0 * speed);
        // Two sets of four legs take turns, so four feet always hold.
        float turn_of = mod(float(x < 4 ? x : x - 3), 2.0);
        bool may = mod(floor(u_time * (3.0 + 9.0 * speed)), 2.0) == turn_of;
        if (along >= 1.0 && may && length(foot.xy - rest) > 0.055) {
            vec2 next = rest + (moving ? way / left * min(0.06, left) : vec2(0.0));
            return y == 3 ? vec4(grip(next), foot.xy) : vec4(0.0);
        }
        return y == 3 ? foot : vec4(min(along, 1.0));
    }
    return vec4(0.0);
}
