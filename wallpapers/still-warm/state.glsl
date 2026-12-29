// 0,0: candle position, its speed
// 1,0: seconds since it was blown out, 1 once set
vec4 state(int x, int y) {
    if (y > 0 || x > 1) return vec4(0.0);
    vec4 old = mem(x, y);
    if (x == 1) {
        if (old.y < 0.5) return vec4(1e3, 1.0, 0.0, 0.0);
        return vec4(u_click_age < u_dt && old.x > 4.0 ? 0.0 : min(old.x + u_dt, 1e3), 1.0, 0.0, 0.0);
    }
    float t = u_time * 0.21;
    vec2 to = vec2(p_side * view().x + 0.5 * sin(t), 0.18 + 0.42 * sin(t * 1.7 + 0.6));
    if (view().x < view().y) to.x = 0.5 * sin(t);
    if (has_pointer()) to = u_pointer;
    if (mem(1, 0).y < 0.5) return vec4(to, 0.0, 0.0);
    vec2 at = mix(old.xy, to, 1.0 - exp(-u_dt * 7.0));
    vec2 speed = (at - old.xy) / max(u_dt, 0.001);
    return vec4(at, mix(old.zw, speed, 1.0 - exp(-u_dt * 4.0)));
}
