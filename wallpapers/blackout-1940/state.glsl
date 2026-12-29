// Row 0, one texel per beam: angle from vertical, turn rate, born
// Texel 15: bomber the crews have hold of, seconds they will keep it
vec4 state(int x, int y) {
    if (y != 0 || (x >= BEAMS && x != 15)) return vec4(0.0);
    vec4 held = mem(15, 0);
    bool pointed = abs(u_pointer.x) < 8.0;
    if (x == 15) {
        float left = max(held.y - u_dt, 0.0);
        float who = held.x;
        for (int i = 0; i < PLANES; i++) {
            vec2 p = plane(i);
            bool lit = abs(bearing(YOURS, p) - mem(YOURS, 0).x) < 0.035 && length(p - u_pointer) < 0.13;
            if (pointed && lit && abs(p.x) < view().x) { who = float(i); left = 6.0; }
        }
        return vec4(who, left, 0.0, 0.0);
    }
    vec4 beam = mem(x, 0);
    float k = float(x);
    // Each crew sweeps its own piece of sky at its own pace.
    float want = 0.52 * sin(u_time * (0.13 + 0.031 * k) * p_sweep + k * 2.1) + 0.16 * sin(u_time * 0.37 * p_sweep + k * 4.0) - lamp(x).x / view().x * 0.52;
    if (held.y > 0.0) want = bearing(x, plane(int(held.x)));
    if (x == YOURS && pointed) want = bearing(x, u_pointer);
    if (beam.z < 0.5) return vec4(want, 0.0, 1.0, 0.0);
    float top = x == YOURS && pointed ? 1.6 : 0.55;
    float rate = mix(beam.y, clamp((want - beam.x) * 4.0, -top, top), 1.0 - exp(-u_dt * 5.0));
    return vec4(beam.x + rate * u_dt, rate, 1.0, 0.0);
}
