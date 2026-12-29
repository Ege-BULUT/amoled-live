// Web geometry, shared by the walk (state.glsl) and the picture (shader.glsl).
const vec2 HUB = vec2(-0.34, 0.16);
const float SPOKES = 17.0;
const float RINGS = 14.0;
const float RADIUS = 1.02;
const float INNER = 0.1;
const int THREADS = 32;
const float TAU = 6.2831853;

float spoke_seed(float i) { return hash1(mod(i, SPOKES) + 3.0); }
float spoke_angle(float i) { return (i + 0.62 * (spoke_seed(i) - 0.5)) * TAU / SPOKES; }
float spoke_reach(float i) { return 1.0 + 0.2 * (spoke_seed(i + 7.0) - 0.5); }

// x: spoke index left of the point, y: 0..1 across the sector,
// z: ring coordinate (whole numbers lie on thread), w: distance stretch
vec4 web_at(vec2 p) {
    vec2 d = p - HUB;
    float r = length(d);
    float a = mod(atan(d.y, d.x), TAU);
    float i = floor(a / TAU * SPOKES);
    if (a < spoke_angle(i)) i -= 1.0;
    if (a >= spoke_angle(i + 1.0)) i += 1.0;
    float a0 = spoke_angle(i);
    float a1 = spoke_angle(i + 1.0);
    float t = clamp((a - a0) / (a1 - a0), 0.0, 1.0);
    float half_angle = (a1 - a0) * 0.5;
    // Straight between spokes, then pulled towards the hub by its own tension.
    float chord = cos(half_angle) / cos((t - 0.5) * 2.0 * half_angle) - 0.1 * 4.0 * t * (1.0 - t);
    float stretch = chord * mix(spoke_reach(i), spoke_reach(i + 1.0), t);
    float u = (r / stretch - INNER) / (RADIUS - INNER);
    return vec4(i, t, sign(u) * pow(abs(u), 0.86) * RINGS, stretch);
}
bool on_web(vec2 p) { return web_at(p).z < RINGS + 0.15; }
float ring_radius(float ring, float stretch) {
    return (INNER + pow(clamp(ring / RINGS, 0.0, 1.0), 1.0 / 0.86) * (RADIUS - INNER)) * stretch;
}
// Closest silk along the line to the hub: feet only ever stand on thread.
vec2 grip(vec2 p) {
    vec4 w = web_at(p);
    if (w.z > RINGS + 0.5) return p;
    vec2 d = p - HUB;
    return HUB + d / max(length(d), 0.001) * ring_radius(clamp(floor(w.z + 0.5), 0.0, RINGS), w.w);
}
vec2 leg_rest(int i) {
    float side = i < 4 ? 1.0 : -1.0;
    int k = i < 4 ? i : i - 4;
    if (k == 0) return vec2(0.27, 0.115 * side);
    if (k == 1) return vec2(0.12, 0.205 * side);
    if (k == 2) return vec2(-0.075, 0.2 * side);
    return vec2(-0.265, 0.13 * side);
}
vec2 turn(vec2 v, float a) { return vec2(v.x * cos(a) - v.y * sin(a), v.x * sin(a) + v.y * cos(a)); }
