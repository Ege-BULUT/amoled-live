// 0: turret angle, elevation, traverse rate, born
// 1: seconds since firing, waiting to fire, ordered point
vec4 state(int x, int y) {
    vec4 gun = mem(0, 0);
    vec4 shot = mem(1, 0);
    if (y != 0 || x > 1) return vec4(0.0);
    if (gun.w < 0.5) return x == 0 ? vec4(-1.0, 0.08, 0.0, 1.0) : vec4(100.0, 0.0, 0.0, 0.0);
    if (u_click_age < u_dt) shot = vec4(shot.x, 1.0, u_click);

    // With no pointer the gunner scans the tree line on his own.
    vec2 want = vec2(-1.1 + 0.3 * sin(u_time * 0.17) + 0.1 * sin(u_time * 0.41), 0.09);
    if (abs(u_pointer.x) < 8.0) want = lay(u_pointer);
    if (shot.y > 0.5) want = lay(shot.zw);

    vec2 off = want - gun.xy;
    float top = 0.55 * p_traverse;
    float rate = clamp(off.x * 2.4, -top, top);
    rate = gun.z + clamp(rate - gun.z, -1.1 * u_dt * p_traverse, 1.1 * u_dt * p_traverse);
    if (x == 0) return vec4(gun.x + rate * u_dt, gun.y + clamp(off.y * 2.0, -0.3, 0.3) * u_dt, rate, 1.0);

    // Reloading takes over a second, so the flash can never strobe.
    bool bears = abs(off.x) < 0.05 && abs(off.y) < 0.07;
    if (shot.y > 0.5 && bears && shot.x > 1.6) return vec4(0.0, 0.0, shot.zw);
    return vec4(min(shot.x + u_dt, 100.0), shot.yzw);
}
