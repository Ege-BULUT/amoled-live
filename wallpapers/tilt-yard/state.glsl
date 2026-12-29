// A sheet of cloth over the whole screen: height, velocity, last pointer.
vec4 state(int x, int y) {
    vec4 c = mem(x, y);
    float dt = min(u_dt, 0.04);
    float around = mem(max(x - 1, 0), y).x + mem(min(x + 1, 63), y).x + mem(x, max(y - 1, 0)).x + mem(x, min(y + 1, 63)).x;
    float v = c.y + ((around - 4.0 * c.x) * 130.0 - c.x * 14.0 - c.y * 1.6) * dt;
    vec2 at = (vec2(float(x), float(y)) + 0.5) / 32.0 - 1.0;
    at *= view();
    if (abs(u_pointer.x) < 8.0 && abs(c.z) < 8.0 && c.z != 0.0) {
        float swept = sd_seg(at, c.zw, u_pointer);
        float speed = min(length(u_pointer - c.zw) / dt, 4.0);
        v += exp(-swept * swept * 90.0) * speed * 9.0 * dt * 10.0;
    }
    if (u_click_age < u_dt) v += exp(-dot(at - u_click, at - u_click) * 45.0) * 45.0;
    return vec4(clamp(c.x + v * dt, -3.0, 3.0), clamp(v, -40.0, 40.0), u_pointer);
}
