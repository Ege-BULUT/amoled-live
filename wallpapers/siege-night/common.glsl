// World is 3.6 wide. A phone stands closer: one engine, the near wall, and higher arcs.
const int SHOTS = 8;
const float SWING = 0.32;
const float FLIGHT = 2.1;
const float WALL = 0.82;
const vec2 ENGINES = vec2(-1.3, -0.74);

bool tall() { return view().x < 1.2; }
float world() { return tall() ? 1.25 : max(1.0, 1.78 / view().x); }
vec2 to_world(vec2 uv) { return uv * world() + (tall() ? vec2(0.1, 0.5) : vec2(0.0)); }
float engine_x(float i) { return i < 0.5 ? ENGINES.x : ENGINES.y; }
float land(float x) { return -0.66 + 0.05 * sin(x * 1.7 + 0.4) + 0.02 * sin(x * 6.0) - 0.08 * smoothstep(0.35, 0.72, x); }
float merlon(float x) { return step(0.42, fract(x / 0.092)) * 0.055; }
float rampart(float x) {
    float h = x > WALL ? 0.02 + merlon(x) : -9.0;
    if (abs(x - 0.93) < 0.13) h = 0.34 + merlon(x + 0.02);
    if (abs(x - 1.56) < 0.15) h = 0.27 + merlon(x);
    // Three screens show the rest of the town wall.
    if (x > 2.4 && mod(x - 2.4, 1.05) < 0.27) h = 0.12 + 0.24 * hash1(floor((x - 2.4) / 1.05) + 3.0) + merlon(x);
    return h;
}
float arm_angle(float age) {
    float down = 3.72;
    float up = 1.25;
    float t = clamp(age / SWING, 0.0, 1.0);
    if (age < 1.1) return mix(down, up, t * t);
    return mix(up, down, smoothstep(1.1, 3.6, age));
}
vec2 pivot(float i) { return vec2(engine_x(i), land(engine_x(i)) + 0.33); }
vec2 arm_tip(float i, float age) { float a = arm_angle(age); return pivot(i) + 0.42 * vec2(cos(a), sin(a)); }
vec2 pot_at(vec4 shot) {
    if (shot.z < SWING) return arm_tip(shot.w, shot.z);
    float s = min((shot.z - SWING) / FLIGHT, 1.0);
    vec2 a = arm_tip(shot.w, SWING);
    return mix(a, shot.xy, s) + vec2(0.0, (0.5 + 0.25 * abs(shot.x - a.x)) * 4.0 * s * (1.0 - s) * (tall() ? 1.3 : 0.62));
}
float burn(float age) {
    float after = age - SWING - FLIGHT;
    if (after < 0.0) return 1.0;
    // A blaze for a few seconds, then embers that take half a minute to die.
    return (1.0 + 0.8 * exp(-after * 5.0)) * (0.7 * exp(-after * 0.42) + 0.3 * smoothstep(30.0, 6.0, after));
}
