// 0: point of the last cut you asked for, seconds since it, 1 once there was one.
// He finishes a cut before he starts the next, so fast clicks cannot strobe.
vec4 state(int x, int y) {
    if (x != 0 || y != 0) return vec4(0.0);
    vec4 cut = mem(0, 0);
    float age = cut.w < 0.5 ? 1000.0 : min(cut.z + u_dt, 1000.0);
    if (u_click_age < u_dt && age > 1.2) return vec4(u_click, 0.0, 1.0);
    return vec4(cut.xy, age, 1.0);
}
