// Beams and bombers, shared by the crews (state.glsl) and the picture.
const int BEAMS = 9;
const int YOURS = 2;
const int PLANES = 10;

// The last four crews only turn out for three screens in a row.
int beams() { return view().x > 3.0 ? BEAMS : 5; }
vec2 lamp(int i) {
    float x = i == 0 ? -1.42 : i == 1 ? -0.72 : i == 2 ? 0.1 : i == 3 ? 0.83 : i == 4 ? 1.46 : i == 5 ? -1.06 : i == 6 ? -0.32 : i == 7 ? 0.47 : 1.14;
    return vec2(x * view().x / 1.75, -0.6);
}
// Loose vees crossing left to right, forever.
vec2 plane(int i) {
    float wave = i < 5 ? 0.0 : 1.0;
    float k = float(i) - wave * 5.0;
    float side = mod(k, 2.0) < 0.5 ? 1.0 : -1.0;
    float rank = floor((k + 1.0) * 0.5);
    float span = view().x + 1.1;
    float x = mod(u_time * 0.045 * p_speed + 1.9 - rank * 0.27 + 0.05 * hash1(k) + wave * span, span * 2.0) - span;
    return vec2(x, 0.56 - 0.07 * wave + side * rank * 0.115 + 0.03 * sin(u_time * 0.3 + k * 2.0) + 0.05 * hash1(k + 3.0));
}
float bearing(int i, vec2 p) { vec2 d = p - lamp(i); return atan(d.x, max(d.y, 0.05)); }
