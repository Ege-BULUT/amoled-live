// Helpers every author shader can call.
float hash1(float n) { return fract(sin(n * 127.1) * 43758.5453); }
float hash2(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x),
               mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
    float sum = 0.0;
    float amp = 0.5;
    for (int i = 0; i < 4; i++) {
        sum += amp * noise(p);
        p = p * 2.03 + 17.0;
        amp *= 0.5;
    }
    return sum;
}
// False on phones and while the pointer is on another screen.
bool has_pointer() { return abs(u_pointer.x) < 8.0; }
float sd_ellipsoid(vec3 p, vec3 r) {
    float k = length(p / r);
    return k * (k - 1.0) / max(length(p / (r * r)), 0.0001);
}
float sd_capsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    return length(pa - ba * clamp(dot(pa, ba) / max(dot(ba, ba), 0.000001), 0.0, 1.0)) - r;
}
float sd_box3(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, vec3(0.0))) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}
mat2 rot(float a) { return mat2(cos(a), sin(a), -sin(a), cos(a)); }
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}
float sd_box(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0);
}
float sd_seg(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a;
    vec2 ba = b - a;
    return length(pa - ba * clamp(dot(pa, ba) / max(dot(ba, ba), 0.000001), 0.0, 1.0));
}
// Size of one character in uv units.
vec2 cell_size() { return G[3].zw * 2.0 / min(G[0].x, G[0].y); }
// Half the visible area in uv units: x is above 1 on a wide screen, y on a tall one.
vec2 view() { return G[0].xy / min(G[0].x, G[0].y); }
// The stroke character that best follows a direction: - / | or a backslash.
float stroke(vec2 dir) {
    float a = atan(dir.y, dir.x);
    a = mod(a + 3.14159265 * 2.0, 3.14159265);
    if (a < 0.42 || a > 2.72) return 45.0;
    if (a < 1.22) return 47.0;
    if (a < 1.92) return 124.0;
    return 92.0;
}
// True where a line crosses this character, so thin lines stay unbroken.
bool on_line(vec2 uv, vec2 a, vec2 b) {
    vec2 c = cell_size();
    vec2 s = vec2(1.0 / c.x, 1.0 / c.y);
    return sd_seg(uv * s, a * s, b * s) < 0.56;
}
// Like stroke(), but shallow lines also pick _ - or ' by height inside the
// character, which triples their vertical resolution.
float line_code(vec2 uv, vec2 a, vec2 b) {
    vec2 d = b - a;
    float code = stroke(d);
    if (code != 45.0) return code;
    float y = (a.y + d.y * (uv.x - a.x) / (abs(d.x) < 0.00001 ? 0.00001 : d.x) - uv.y) / cell_size().y;
    if (y < -0.2) return 95.0;
    if (y > 0.24) return 39.0;
    return 45.0;
}
// Character of a w x h block of art.txt whose top-left corner sits at `at`.
// Snapped to the grid, so drawn art keeps its shape while it moves.
float sprite(vec2 uv, vec2 at, int col, int row, int w, int h) {
    vec2 c = cell_size();
    int x = int(floor(uv.x / c.x + 0.001) - floor(at.x / c.x + 0.001));
    int y = int(floor(at.y / c.y + 0.001) - floor(uv.y / c.y + 0.001));
    if (x < 0 || y < 0 || x >= w || y >= h) return 32.0;
    return art(col + x, row + y);
}
