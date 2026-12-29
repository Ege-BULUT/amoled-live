const int DROPS = 18;
const float FALL = 2.8; // seconds between two drops

// The water: rows 0 to 59 hold how far the paint at a place has come (xy) and the current (zw).
vec4 water(vec2 uv) {
    vec2 g = (uv / (view() * 1.06) * 0.5 + 0.5) * vec2(63.0, 59.0);
    g = clamp(g, vec2(0.0), vec2(62.999, 58.999));
    // Quadratic B-spline, so that no line of paint kinks at a grid point.
    vec2 c = clamp(floor(g + 0.5), vec2(1.0), vec2(62.0, 58.0)), f = clamp(g - c, -0.5, 0.5);
    vec2 a = 0.5 * (0.5 - f) * (0.5 - f), b = 0.75 - f * f, d = 0.5 * (0.5 + f) * (0.5 + f);
    int x = int(c.x), y = int(c.y);
    return a.y * (a.x * mem(x - 1, y - 1) + b.x * mem(x, y - 1) + d.x * mem(x + 1, y - 1))
         + b.y * (a.x * mem(x - 1, y) + b.x * mem(x, y) + d.x * mem(x + 1, y))
         + d.y * (a.x * mem(x - 1, y + 1) + b.x * mem(x, y + 1) + d.x * mem(x + 1, y + 1));
}
