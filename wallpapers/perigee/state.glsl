// 0,0: direction to the Sun, and 1 once it is set
// 1,0: seconds since the eclipse began
vec4 state(int x, int y) {
    if (y > 0 || x > 1) return vec4(0.0);
    vec4 old = mem(x, y);
    if (x == 1) {
        float age = mem(0, 0).w < 0.5 ? 1e3 : min(old.x + u_dt, 1e3);
        return vec4(u_click_age < u_dt && age > ECLIPSE ? 0.0 : age);
    }
    float phase = 1.95 * sin(u_time * 0.07 * p_pace + 0.3);
    vec3 sun = vec3(sin(phase), 0.22, cos(phase));
    if (has_pointer()) {
        vec3 m = moon();
        vec2 s = (u_pointer - m.xy) / m.z;
        sun = vec3(s, mix(1.1, -0.45, smoothstep(0.0, 2.4, length(s))));
    }
    sun = normalize(sun);
    if (old.w < 0.5) return vec4(sun, 1.0);
    return vec4(normalize(mix(old.xyz, sun, 1.0 - exp(-u_dt * 5.0)) + 1e-4), 1.0);
}
