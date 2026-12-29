// art.txt holds the ships and what they say:
//   rows 0..71   four ships, 176 x 36 each, two across; to their right the same four
//                far away, 80 x 16 each. A character is 33 + material * 6 + stroke
//   rows 72..79  two halves of a conversation in Morse, four lines each, blank = lamp off
//   row 80       the answer to a click
const float NEAR = 252.0; // characters from one ship to the next
const float FAR = 170.0;

// Four numbers per ship, in characters from her middle: funnel, funnel top, lamp, lamp height.
vec4 fittings(int kind) {
    if (kind == 0) return vec4(-6.0, 28.0, 19.0, 19.0);
    if (kind == 1) return vec4(-64.0, 23.0, 30.0, 18.0);
    if (kind == 2) return vec4(-8.0, 19.0, 25.0, 17.0);
    return vec4(-6.0, 29.0, 19.0, 15.0);
}
float half_length(int kind) { return kind == 0 ? 72.0 : kind == 1 ? 78.0 : kind == 2 ? 37.0 : 64.0; }
int kind_of(float slot) {
    int k = int(mod(slot, 4.0));
    return k == 1 ? 2 : k == 2 ? 1 : k;
}

float keyed(int line, float unit) {
    if (unit < 0.0) return 0.0;
    return art(int(mod(unit, 512.0)), line + int(unit / 512.0)) == 35.0 ? 1.0 : 0.0;
}
// A shutter lamp glows on and fades; it never snaps.
float key_at(int line, float u) {
    float n = floor(u);
    return mix(keyed(line, n - 1.0), keyed(line, n), smoothstep(0.0, 0.45, u - n));
}
// One character of a drawn ship is one on screen, unless somebody chose a very different
// canvas size. Then the ships keep their size and are drawn finer or coarser.
float grain() {
    float k = cell_size().y * 54.0;
    return abs(k - 1.0) < 0.21 ? 1.0 : k;
}
// Which character of the column stands at x. A phone starts with a ship under the moon.
float along(float x, float t) { return x - floor(t * 0.8) + (view().y > 1.4 ? 112.0 : 0.0); }
float signal(float slot) {
    float beat = u_time * 2.6 * p_morse;
    // The ship nearest to a click drops her chat and answers.
    float asked = floor(along(u_click.x / cell_size().x * grain(), u_time - u_click_age) / NEAR);
    float reply = u_click_age * 2.6 * p_morse - 3.0;
    if (asked == slot && reply < 78.0) return key_at(80, reply);
    // Neighbours talk in pairs, and every pair is somewhere else in the conversation.
    float pair = floor(slot * 0.5);
    return key_at(72 + 4 * int(mod(slot, 2.0)), mod(beat + pair * 397.0, 1536.0));
}

vec4 cell(vec2 uv) {
    vec2 cs = cell_size();
    float k = grain();
    vec2 id = floor(floor(uv / cs + 0.001) * k + 0.001);
    bool tall = view().y > 1.4;
    float horizon = floor((tall ? -0.5 : -0.2) / cs.y * k);
    vec2 moon = tall ? vec2(0.3, 1.05) : vec2(-0.72, 0.56);
    float t = u_time;
    float aside = abs(uv.x - moon.x);
    float shine = 0.6 + 0.5 * exp(-aside * 0.6); // moonlight reaching a hull this far along
    vec3 cold = p_moon;

    // The near column.
    float wx = along(id.x, t);
    float slot = floor(wx / NEAR);
    int kind = kind_of(slot);
    float lx = wx - slot * NEAR - 124.0 - floor(18.0 * (hash1(slot + 5.0) - 0.5)); // from her middle
    float roll = p_swell * (kind == 2 ? 1.6 : 0.7) * sin(t * 0.55 + slot * 2.0);
    float water = horizon - 6.0;
    float up = id.y - water - floor(roll * lx / 88.0 + p_swell * 0.6 * sin(t * 0.41 + slot) + 0.5);
    vec4 fit = fittings(kind);
    vec2 lamp = vec2(lx - fit.z, up - fit.w);

    if (abs(lx) < 88.0 && up >= 0.0 && up < 36.0 && id.y >= water) {
        if (abs(lamp.x) + 2.0 * abs(lamp.y) < 4.5) {
            float on = signal(slot);
            if (on > 0.04) return vec4(mix(p_lamp, vec3(1.0, 0.95, 0.8), 0.5 * on * step(abs(lamp.x), 1.5)) * on, 64.0);
        }
        float c = art(int(lx) + 88 + (kind % 2) * 176, 35 - int(up) + (kind / 2) * 36);
        if (c != 32.0) {
            int code = int(c) - 33;
            int mat = code / 6;
            int s = code % 6;
            float glyph = s == 0 ? 45.0 : s == 1 ? 47.0 : s == 2 ? 124.0 : s == 3 ? 92.0 : s == 4 ? 95.0 : 39.0;
            float side = uv.x < moon.x ? 1.0 : -1.0; // the moon is to starboard or to port
            float l;
            if (mat == 0) { l = 0.1 + 0.008 * up; glyph = mod(id.y, 3.0) < 1.0 ? 61.0 : 35.0; }
            else if (mat == 1) { l = 0.23; glyph = 72.0; }
            else if (mat == 2) l = s == 2 ? 0.5 : 0.95; // masts stay below what glows
            else if (mat == 3) l = side < 0.0 ? 0.75 : 0.22;
            else if (mat == 4) l = side > 0.0 ? 0.75 : 0.22;
            else if (mat == 5) l = 0.34;
            else { l = 0.2; glyph = 37.0; }
            vec3 rgb = cold * l * (0.3 + shine);
            float d = dot(lamp * vec2(0.5, 1.0), lamp * vec2(0.5, 1.0));
            if (d < 60.0) rgb += p_lamp * signal(slot) * exp(-d * 0.07) * (mat < 2 ? 0.25 : 0.5);
            return vec4(rgb, glyph);
        }
    }

    // The far column, hull down on the horizon.
    float fx = id.x - floor(t * 0.25);
    float fslot = floor(fx / FAR);
    float flx = fx - fslot * FAR - 85.0 - floor(40.0 * (hash1(fslot + 11.0) - 0.5));
    float fup = id.y - horizon;
    if (abs(flx) < 40.0 && fup >= 0.0 && fup < 16.0) {
        int far = int(hash1(fslot + 3.0) * 4.0);
        if (hash1(fslot + 7.0) > 0.62 && abs(flx - 4.5) < 1.6 && fup == 8.0) {
            float on = key_at(72 + 4 * (far % 2), mod(t * 2.9 * p_morse + fslot * 211.0, 1536.0));
            if (on > 0.05) return vec4(p_lamp * on, 42.0);
        }
        float c = art(int(flx) + 392, 15 - int(fup) + (far / 2) * 36 + (far % 2) * 16);
        if (c != 32.0) {
            int code = int(c) - 33;
            int mat = code / 6;
            int s = code % 6;
            float glyph = s == 0 ? 45.0 : s == 1 ? 47.0 : s == 2 ? 124.0 : s == 3 ? 92.0 : s == 4 ? 95.0 : 39.0;
            return vec4(cold * (mat < 2 ? 0.07 : 0.2) * (0.2 + shine), mat < 2 ? 61.0 : glyph);
        }
    }

    if (id.y >= horizon) {
        // Smoke, from this ship and from the one ahead of her.
        float smoke = 0.0;
        for (int i = 0; i < 2; i++) {
            float n = slot + float(i);
            vec4 f = fittings(kind_of(n));
            float s = n * NEAR + 124.0 + floor(18.0 * (hash1(n + 5.0) - 0.5)) + f.x - wx;
            if (s < 0.0 || s > 210.0) continue;
            float mid = water + f.y + 15.0 * (1.0 - exp(-s / 60.0)) + 2.5 * sin(s * 0.05 + t * 0.3 + n) * min(s / 60.0, 1.0);
            float wide = 1.0 + s * 0.045;
            float body = 1.0 - abs(id.y - mid) / wide;
            if (body > 0.0) smoke = max(smoke, body * (0.35 + noise(vec2(s * 0.09 + t * 0.7, (id.y - mid) * 0.35 + n * 9.0))) * exp(-s / 90.0));
        }
        float d = length(uv - moon);
        float glowing = 1.05 * exp(-d * 1.9) + 0.13 * exp(-d * 0.45);
        // Too far from the moon for a cloud to show.
        float f = glowing < 0.035 ? 0.0 : fbm(vec2(uv.x * 1.15 - t * 0.011, uv.y * 3.1 + 4.0));
        float cover = smoothstep(0.62 - 0.36 * p_cloud, 0.86 - 0.3 * p_cloud, f);
        if (d < 0.084) {
            float mare = noise(uv * 26.0 + 3.0);
            return vec4(cold * (1.12 - 0.85 * cover) * (mare > 0.6 ? 0.78 : 1.0), mare > 0.6 ? 37.0 : 64.0);
        }
        float lining = cover * (1.0 - cover) * 4.0;
        float l = glowing * (0.28 * cover + 0.85 * lining) * smoothstep(0.0, 14.0, id.y - horizon);
        if (smoke > 0.16) return vec4(cold * smoke * (0.12 + 0.3 * shine), smoke > 0.6 ? 37.0 : smoke > 0.4 ? 41.0 : smoke > 0.27 ? 58.0 : 46.0);
        if (l > 0.036) return vec4(cold * l, l < 0.07 ? 46.0 : l < 0.13 ? 45.0 : l < 0.26 ? 126.0 : l < 0.45 ? 61.0 : 35.0);
        // Air over the horizon, bright under the moon.
        float haze = exp(-(id.y - horizon) * 0.16) * (0.13 + 0.42 * exp(-aside * 1.2));
        if (haze > 0.05) return vec4(cold * haze, haze > 0.25 ? 61.0 : haze > 0.12 ? 45.0 : 46.0);
        float star = hash2(id + 17.0);
        if (star > 0.9955 && cover < 0.1 && id.y - horizon > 9.0) return vec4(cold * (0.25 + 60.0 * (star - 0.9955)), star > 0.9985 ? 43.0 : 46.0);
        return vec4(0.0, 0.0, 0.0, 32.0);
    }

    // The sea. depth: 0 at the horizon, growing towards the viewer.
    float depth = (horizon + 0.5 - id.y) * cs.y / k;
    float size = 0.16 + 1.5 * depth;
    float phase = 8.5 * log(depth + 0.04) + 1.3 * sin(uv.x * 1.1 / (0.35 + depth) + t * 0.13) + t * 0.55;
    float swell = 0.5 + 0.5 * sin(phase) * min(p_swell, 1.6);
    float chop = noise(vec2(uv.x * 5.2 / size + t * 0.25, id.y * 1.37 + t * 0.55));
    float fine = noise(vec2(uv.x * 15.0 / size - t * 0.4, id.y * 2.3 - t * 0.3));
    float path = exp(-pow(aside / (0.09 + 0.36 * depth), 2.0));
    float glint = path * (0.55 + 0.7 * swell) * smoothstep(0.32, 0.86, chop * 0.62 + fine * 0.6);
    // Between ships and moon the water is dark.
    float below = water - id.y;
    if (below > 0.0 && abs(lx) < half_length(kind) + 4.0) glint *= smoothstep(2.0, 13.0, below + 6.0 * chop);

    // Foam: at the stem, along the side, and the wake.
    float bow = half_length(kind);
    if (id.y <= water && id.y > water - 3.0) {
        float ahead = lx - bow;
        float foam = ahead > 0.0 ? exp(-ahead / 5.0) : ahead > -2.0 * bow ? 0.28 + 0.8 * exp(ahead / 9.0) : 0.5 * exp((ahead + 2.0 * bow) / 45.0);
        foam *= (0.55 + 0.9 * fine) * (id.y == water ? 1.0 : 0.5);
        if (foam > 0.16) return vec4(cold * foam * (0.25 + 0.75 * shine), foam > 0.62 ? 119.0 : foam > 0.35 ? 126.0 : 45.0);
    }
    // The lamp in the water, broken by the chop.
    if (below > 0.0 && below < 22.0 && abs(lamp.x) < 2.0 + below * 0.25 && chop + 0.3 * fine > 0.55 + below * 0.012) {
        float on = signal(slot) * exp(-below * 0.11);
        if (on > 0.05 && on > glint) return vec4(p_lamp * on * 0.7, 126.0);
    }
    if (glint > 0.07) return vec4(cold * min(glint * 1.25, 1.0), glint > 0.75 ? 61.0 : glint > 0.42 ? 126.0 : glint > 0.2 ? 45.0 : 46.0);
    float crest = smoothstep(0.8, 1.0, swell) * smoothstep(0.35, 0.8, chop);
    float dim = crest * (0.17 + 0.25 * exp(-aside * 0.8)) * (0.5 + depth);
    if (dim > 0.03) return vec4(cold * dim, fine > 0.5 ? 126.0 : 45.0);
    return vec4(0.0, 0.0, 0.0, 32.0);
}
