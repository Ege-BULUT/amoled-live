// The road, shared by the walk (state.glsl) and the picture (shader.glsl).
// Scene space: x runs along the branch, y away from it. On a phone the whole
// scene is turned, so the ants climb.
const int MOST = 32; // ants in one lane

bool climbing() { return view().y > 1.4; }
vec2 to_scene(vec2 uv) { return climbing() ? vec2(uv.y, -uv.x) : uv; }
vec2 to_screen(vec2 p) { return climbing() ? vec2(-p.y, p.x) : p; }

// Both lanes form a ring that leaves the screen on one side and enters on the other.
float ring() { return 2.0 * (max(view().x, view().y) + 0.7); }
float ants() { return min(floor(ring() * p_crowd / 1.0), float(MOST)); }

float middle(float x) { return -0.17 + 0.085 * sin(x * 0.95 + 0.6) + 0.035 * sin(x * 2.3 + 1.1); }
float slope(float x) { return 0.08075 * cos(x * 0.95 + 0.6) + 0.0805 * cos(x * 2.3 + 1.1); }
float thick(float x) { return 0.07 + 0.012 * sin(x * 3.7) + 0.01 * sin(x * 1.3 + 2.0); }
