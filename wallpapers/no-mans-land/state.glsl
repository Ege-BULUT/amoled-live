// 0: where the burning shell opened, its age, its swing (0 before the first one)
// 1: where the climbing rocket will open, seconds climbed, 1 while it climbs
vec4 state(int x, int y) {
    if (y != 0 || x > 1) return vec4(0.0);
    vec4 shell = mem(0, 0);
    vec4 rocket = mem(1, 0);
    float age = shell.w == 0.0 ? 1000.0 : min(shell.z + u_dt, 1000.0);
    bool opens = rocket.w > 0.5 && rocket.z >= 0.9;
    if (x == 0) return opens ? vec4(rocket.xy, 0.0, 1.0 + mod(u_time, 6.0)) : vec4(shell.xy, age, max(shell.w, 0.5));

    if (rocket.w > 0.5) return opens ? vec4(0.0) : vec4(rocket.xy, rocket.z + u_dt, 1.0);
    // One rocket at a time, so clicking fast cannot make the sky flicker.
    if (u_click_age < u_dt) return vec4(u_click.x, max(u_click.y, 0.3), 0.0, 1.0);
    if (age > p_burn + 2.5) {
        float n = floor(u_time);
        // Three screens in a row: over time every part of the line gets its light.
        float reach = view().x > 3.0 ? 3.6 : min(view().x, 1.7);
        return vec4(reach * (1.25 * hash1(n + 4.0) - 0.75), 0.72 + 0.12 * hash1(n), 0.0, 1.0);
    }
    return vec4(0.0);
}
