// art.txt is the cloth itself, written as wool rather than as letters. Every
// character is 33 + colour * 11 + stitch. Stitches 0-3 are laid thread running - / | \ ,
// 4 is chain mail, 5-10 are outline running - / | \ _ '. Rows:
//   0..359   five lengths of cloth, 512 stitches long and 68 high, each followed by
//            4 rows of notes that say which horse's legs go there
//   360..385 the two borders, 13 rows each
//   386..441 horses' legs, two gaits of eight frames, 80 x 14 each
const float LONG = 2560.0;
const float BAND = 98.0; // border, line, story, line, border

vec3 wool(int k) {
    if (k == 0) return p_madder;
    if (k == 1) return p_woad;
    if (k == 2) return vec3(0.93, 0.68, 0.14);
    if (k == 3) return vec3(0.44, 0.66, 0.34);
    if (k == 4) return vec3(0.95, 0.88, 0.72);
    if (k == 5) return vec3(0.84, 0.47, 0.27);
    if (k == 6) return vec3(0.08, 0.52, 0.48);
    return vec3(0.55, 0.69, 0.84);
}
int note(float x, int n) {
    return int(art(int(mod(x, 512.0)), int(floor(x / 512.0)) * 72 + 68 + n)) - 33;
}
// Colour and stitch at one place of the band, or -1 for bare cloth. y counts down.
int thread_at(float x, float y) {
    if (y < 0.0 || y >= BAND) return -1;
    if (y < 13.0) return int(art(int(mod(x, 512.0)), 360 + int(y))) - 33;
    if (y >= 85.0) return int(art(int(mod(x + 100.0, 512.0)), 373 + int(y) - 85)) - 33;
    if (y == 13.0 || y == 84.0) return 2 * 11 + 5;
    float row = y - 15.0;
    if (row < 0.0 || row > 67.0) return -1;
    x = mod(x, LONG);
    int got = int(art(int(mod(x, 512.0)), int(floor(x / 512.0)) * 72 + int(row))) - 33;
    if (got >= 0 || row < 50.0 || row > 63.0) return got;
    // Legs walk under the bodies.
    int at = note(x, 0);
    if (at < 0) return -1;
    int kind = note(x, 3);
    bool flip = kind % 2 == 1;
    float start = floor(x - float(flip ? 79 - at : at) + 0.5);
    int frame = int(mod(floor(u_time * (kind > 1 ? 3.2 : 2.0) + hash1(start) * 8.0), 8.0)) + (kind > 1 ? 8 : 0);
    // Six frames fit side by side; the last two of a gait go on a second line.
    int gait = frame / 8;
    int f = frame % 8;
    int leg = int(art((f % 6) * 80 + at, 386 + gait * 28 + (f / 6) * 14 + int(row) - 50)) - 33;
    if (leg < 0) return -1;
    int c = leg / 11;
    int s = leg % 11;
    if (flip) s = s == 1 ? 3 : s == 3 ? 1 : s == 6 ? 8 : s == 8 ? 6 : s;
    int two = note(x, c < 2 ? 1 : 2);
    return (c % 2 == 0 ? two % 8 : two / 8) * 11 + s;
}

vec4 cell(vec2 uv) {
    vec2 cs = cell_size();
    // One stitch is one character unless somebody chose a very different canvas size.
    float k = cs.y * 54.0;
    if (abs(k - 1.0) < 0.21) k = 1.0;
    vec2 id = floor(uv / cs + 0.001) * k;

    // Tall screens hang two lengths of the cloth one above the other.
    bool tall = view().y > 1.4;
    float pitch = BAND + (tall ? 5.0 : 60.0);
    float y = id.y + (tall ? 0.0 : pitch * 0.5);
    float band = floor(y / pitch);
    y = (pitch + BAND) * 0.5 - 1.0 - (y - band * pitch);
    float world = id.x - band * 930.0 - floor(u_time * 2.4 * p_drift) + 700.0;

    // The breeze: slow swells along the cloth. High up it hangs looser.
    float loose = p_breeze * (1.0 - y / BAND * 0.75);
    float a = world * 0.021 - u_time * 0.62 + band * 2.0;
    float b = world * 0.049 + y * 0.05 - u_time * 1.05;
    float swell = sin(a) + 0.5 * sin(b);
    vec2 at = vec2(world + floor(loose * 1.5 * cos(b + 0.6) + 0.5), y + floor(p_breeze * 0.8 * swell + 0.5));

    // The candle, and the stitches that rise to it.
    float near = 0.0;
    if (has_pointer()) {
        vec2 d = uv - u_pointer;
        near = exp(-dot(d, d) * 9.0) * p_candle;
        at -= floor(d / cs * k * 0.16 * near + 0.5) * vec2(1.0, -1.0);
    }

    int got = thread_at(floor(at.x + 0.5), floor(at.y + 0.5));
    if (got < 0) return vec4(0.0, 0.0, 0.0, 32.0);
    int style = got % 11;
    vec3 rgb = wool(got / 11);
    vec2 s = floor(at + 0.5);

    // Laid work: strands that differ a little, held down by a couching stitch now and then.
    float code;
    float tone = 1.0;
    if (style < 4) {
        float strand = style == 0 ? s.y * 3.0 : style == 2 ? s.x : style == 1 ? s.x + s.y : s.x - s.y;
        float along = style == 0 ? s.x : s.y * 2.0;
        tone = 0.8 + 0.3 * hash1(strand * 0.37 + 3.0);
        code = style == 0 ? 61.0 : style == 1 ? 47.0 : style == 2 ? 124.0 : 92.0;
        if (mod(along + floor(hash1(strand) * 3.0) * 4.0, 12.0) < 1.0) { code = 43.0; tone *= 1.2; }
    } else if (style == 4) {
        code = mod(s.x + s.y, 2.0) < 1.0 ? 111.0 : 56.0;
        tone = 0.85;
    } else {
        code = style == 5 ? 45.0 : style == 6 ? 47.0 : style == 7 ? 124.0 : style == 8 ? 92.0 : style == 9 ? 95.0 : 39.0;
        tone = 1.05;
    }
    float fold = clamp(0.98 + p_breeze * 0.13 * (cos(a) + 0.6 * cos(b)), 0.35, 1.3);
    // With a candle on the cloth the rest of the room is darker.
    if (has_pointer()) fold *= 1.0 - 0.3 * min(p_candle, 1.0) + 0.95 * near;
    // Wool gets brighter only up to its own colour. Beyond that it is the flame that shows.
    float full = max(rgb.r, max(rgb.g, rgb.b));
    float l = tone * fold;
    rgb *= min(l, 1.0 / full);
    rgb += max(l * full - 1.0, 0.0) * vec3(0.5, 0.36, 0.16) + near * vec3(0.16, 0.085, 0.02);
    return vec4(rgb, code);
}
