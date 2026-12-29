// The armour is ray marched, but only where the blade currently throws light.
float ell(vec3 p, vec3 r) {
    float a = length(p / r);
    return a * (a - 1.0) / max(length(p / (r * r)), 0.001);
}
float cap(vec3 p, vec3 a, vec3 b, float r) {
    vec3 ba = b - a;
    return length(p - a - ba * clamp(dot(p - a, ba) / dot(ba, ba), 0.0, 1.0)) - r;
}
// x: distance, y: 1 iron, 2 laced plates, 3 gold crest, 4 face mask, 5 sleeve
vec2 pick(vec2 a, vec2 b) { return a.x < b.x ? a : b; }
vec2 armour(vec3 p) {
    vec3 m = vec3(abs(p.x), p.y, p.z);
    vec2 d = vec2(max(ell(p - vec3(0.0, 0.4, 0.0), vec3(0.265, 0.27, 0.3)), 0.37 - p.y), 1.0);
    d = pick(d, vec2(ell(p - vec3(0.0, 0.385, 0.2), vec3(0.25, 0.028, 0.2)), 1.0));
    // Neck guard: four flared lames, open at the face.
    float k = clamp((p.y - 0.05) / 0.33, 0.0, 1.0);
    float r = mix(0.5, 0.29, k) + 0.022 * (1.0 - fract(k * 4.0));
    float neck = max(abs(length(p.xz) - r) - 0.016, max(max(p.y - 0.38, 0.05 - p.y), p.z - 0.17));
    d = pick(d, vec2(neck * 0.7, 2.0));
    d = pick(d, vec2(ell(m - vec3(0.315, 0.35, 0.17), vec3(0.075, 0.08, 0.03)), 3.0));
    // Crest: two flat horns.
    vec3 h = vec3(m.x, m.y, (p.z - 0.27) * 0.55);
    float horn = min(cap(h, vec3(0.03, 0.44, 0.0), vec3(0.19, 0.62, 0.0), 0.034), cap(h, vec3(0.19, 0.62, 0.0), vec3(0.27, 0.95, 0.0), 0.027));
    d = pick(d, vec2(horn, 3.0));
    float mask = ell(p - vec3(0.0, 0.19, 0.07), vec3(0.165, 0.225, 0.19));
    mask = smin(mask, ell(p - vec3(0.0, 0.215, 0.265), vec3(0.032, 0.065, 0.04)), 0.05);
    d = pick(d, vec2(mask, 4.0));
    d = pick(d, vec2(ell(p - vec3(0.0, -0.68, 0.0), vec3(0.43, 0.66, 0.29)), 2.0));
    // Shoulder boards hang from cords and lean outwards.
    vec3 s = m - vec3(0.56, -0.33, 0.03);
    s.xy = rot(0.16) * s.xy;
    vec3 b = abs(s) - vec3(0.15, 0.28, 0.13);
    d = pick(d, vec2(length(max(b, vec3(0.0))) + min(max(b.x, max(b.y, b.z)), 0.0) - 0.03, 2.0));
    float arm = min(cap(m, vec3(0.5, -0.4, 0.05), vec3(0.45, -0.78, 0.28), 0.1), cap(m, vec3(0.45, -0.78, 0.28), vec3(0.07, -0.62, 0.47), 0.078));
    return pick(d, vec2(arm, 5.0));
}

// Exposure left behind by one cut, and the cutting edge itself in y.
vec2 cut(vec2 q, vec2 n, float age) {
    float along = dot(q, n);
    float when = 0.5 * (along + 1.5) / 3.0;
    float seen = age - when;
    float glow = smoothstep(-0.02, 0.05, seen) * exp(-max(seen, 0.0) * 0.85 / p_dusk);
    // The edge travels on an arc, brightest in its middle.
    vec2 cs = cell_size();
    float side = dot(q, vec2(-n.y, n.x));
    float at = age / 0.5 * 3.0 - 1.5 - 0.22 * side * side;
    bool edge = age < 0.52 && abs(along - at) * length(n / cs) < 0.55 && abs(side) < 1.25;
    return vec2(glow, edge ? 1.0 - 0.6 * abs(side) / 1.25 : 0.0);
}

vec4 cell(vec2 uv) {
    bool wide = view().x > 1.2;
    vec2 q = uv - (wide ? vec2(-0.52, -0.06) : vec2(0.0, -0.12));
    vec2 cs = cell_size();

    vec2 ask = mem(0, 0).xy;
    float since = mem(0, 0).w > 0.5 ? mem(0, 0).z : 1000.0;

    // Drawn sword at rest: a chord with a shallow curve.
    vec2 hilt = vec2(0.1, -0.6);
    vec2 tip = wide ? vec2(1.5, 0.2) : vec2(0.68, 0.98);
    vec2 chord = tip - hilt;
    float len = length(chord);
    vec2 dir = chord / len;
    vec2 nor = vec2(-dir.y, dir.x);
    float u = dot(q - hilt, dir) / len;
    float bow = -0.055 * 4.0 * u * (1.0 - u);
    float off = dot(q - hilt, nor) - bow;
    float gleam_at = fract(u_time * 0.055) * 1.8 - 0.4;
    float gleam = exp(-(u - gleam_at) * (u - gleam_at) * 26.0);

    float cycle = u_time / p_wait;
    float turn_no = floor(cycle);
    float a = 0.5 + 2.2 * hash1(turn_no + 2.0);
    float age = fract(cycle) * p_wait - 2.0;
    vec2 way = vec2(cos(a), sin(a) * (hash1(turn_no) > 0.5 ? 1.0 : -1.0));
    vec2 mine = age > 0.0 ? cut(q, way, age) : vec2(0.0);
    vec2 yours = vec2(0.0);
    vec2 to = ask - (uv - q) - vec2(0.0, 0.1);
    vec2 n = to / max(length(to), 0.01);
    if (since < 9.0) {
        yours = cut(q, n, since);
        mine *= smoothstep(6.0, 8.5, since);
    }
    vec2 slash = max(mine, yours);
    if (slash.y > 0.0) {
        vec2 t = yours.y > mine.y ? n : way;
        float side = dot(q, vec2(-t.y, t.x));
        float gone = (yours.y > mine.y ? since : age) / 0.5 * 3.0 - 1.5 - 0.22 * side * side;
        vec2 on = q + t * (gone - dot(q, t));
        return vec4(p_steel * (0.5 + slash.y), line_code(q, on, on + vec2(-t.y, t.x) - t * 0.44 * side));
    }

    // The sword: guard, wrapped grip, then steel two characters thick.
    if (u > -0.2 && u < 1.0) {
        float cells = off * length(nor / cs);
        float swing = smoothstep(0.0, 0.25, min(abs(age), 9.0)) * smoothstep(0.1, 0.6, since);
        if (abs(u) < 0.012 && abs(off) < 0.055) return vec4(p_gold * 0.55, 79.0);
        if (u < 0.0 && abs(cells) < 0.9) return vec4(p_lacing * 0.35, 88.0);
        if (u > 0.0 && abs(cells) < 0.55) {
            vec2 on = hilt + dir * u * len + nor * bow;
            return vec4(p_steel * (0.2 + 0.95 * gleam + 0.6 * slash.x) * swing, line_code(q, on, on + dir + nor * bow * 0.1));
        }
        if (u > 0.0 && u < 0.97 && cells > 0.0 && cells < 1.5) return vec4(p_steel * (0.05 + 0.25 * gleam) * swing, 46.0);
    }

    // What the resting blade throws back on him.
    float us = clamp(u, 0.0, 1.0);
    float d_blade = length(q - hilt - dir * us * len);
    float rest = exp(-d_blade * 3.6) * (0.2 + 0.75 * exp(-pow(us - gleam_at, 2.0) * 9.0));
    // Below the belt he goes back to the dark, whatever the light does.
    float sink = smoothstep(-1.12, -0.8, q.y);
    rest *= sink;
    slash.x *= sink;
    float expose = rest + slash.x * 1.25;
    if (expose < 0.012 || abs(q.x) > 0.95 || q.y > 1.05) return vec4(0.0, 0.0, 0.0, 32.0);

    vec3 ro = vec3(0.0, 0.0, 4.2);
    vec3 rd = normalize(vec3(q, -4.0));
    float t = 3.4;
    vec2 hit = vec2(1.0, 0.0);
    for (int i = 0; i < 56; i++) {
        hit = armour(ro + rd * t);
        if (hit.x < 0.004) break;
        t += hit.x * 0.85;
        if (t > 4.9) break;
    }
    if (hit.x > 0.02) return vec4(0.0, 0.0, 0.0, 32.0);
    vec3 p = ro + rd * t;
    vec2 e = vec2(0.007, 0.0);
    vec3 nrm = normalize(vec3(armour(p + e.xyy).x - armour(p - e.xyy).x, armour(p + e.yxy).x - armour(p - e.yxy).x, armour(p + e.yyx).x - armour(p - e.yyx).x));
    // Light arrives from the steel: from the side the cut came from, or from below.
    vec2 from = yours.x > mine.x ? -n : -way;
    vec3 l1 = normalize(vec3(from * 0.8, 0.75));
    vec3 l2 = normalize(vec3(hilt + dir * us * len - q, 0.35));
    vec3 v = -rd;
    float s1 = 0.1 + 0.9 * max(dot(nrm, l1), 0.0) + 1.3 * pow(max(dot(nrm, normalize(l1 + v)), 0.0), 30.0);
    float s2 = 0.06 + 0.9 * max(dot(nrm, l2), 0.0) + 0.7 * pow(max(dot(nrm, normalize(l2 + v)), 0.0), 20.0);
    float lit = slash.x * 1.15 * s1 + rest * s2;

    float col = floor(uv.x / cs.x);
    vec3 tint = vec3(0.6, 0.66, 0.78);
    float code = 58.0;
    float kind = hit.y;
    if (kind < 1.5) {
        // Ribbed bowl: strokes run to the crown, rivets between.
        float rib = fract(atan(p.x, p.z + 0.05) * 3.6);
        vec2 up = vec2(-p.x, 0.68 - p.y + 0.05);
        code = p.y < 0.4 ? 61.0 : rib < 0.42 ? stroke(up) : 46.0;
        if (p.y >= 0.4 && rib >= 0.42 && fract(p.y * 13.0) < 0.3) code = 111.0;
    } else if (kind < 2.5) {
        // Lames: a lacquered lip, then two rows of silk cord.
        float row = floor(fract(p.y / 0.066) * 3.0);
        bool lip = row < 0.5;
        tint = lip ? vec3(0.5, 0.55, 0.68) : mix(p_lacing, vec3(1.0), 0.08);
        code = lip ? 61.0 : mod(col + row, 2.0) < 0.5 ? 72.0 : 34.0;
        if (lip) lit *= 0.75;
    } else if (kind < 3.5) {
        tint = p_gold;
        lit = lit * 1.25;
        code = lit > 0.5 ? 64.0 : lit > 0.2 ? 37.0 : 43.0;
    } else if (kind < 4.5) {
        vec2 f = vec2(abs(p.x), p.y);
        code = lit > 0.45 ? 37.0 : lit > 0.18 ? 42.0 : 45.0;
        if (sd_seg(f, vec2(0.045, 0.283), vec2(0.12, 0.3)) < 0.026) {
            // Eyes: wet, so they answer first.
            if (sd_seg(f, vec2(0.075, 0.287), vec2(0.09, 0.291)) < 0.013) return vec4(p_steel * min(expose * 1.5, 1.0), 111.0);
            return vec4(0.0, 0.0, 0.0, 32.0);
        }
        if (sd_seg(f, vec2(0.02, 0.135), vec2(0.11, 0.1)) < 0.014) { code = 126.0; lit *= 1.5; }
        if (sd_box(f - vec2(0.0, 0.07), vec2(0.075, 0.012)) < 0.0) code = 87.0;
    } else {
        tint = vec3(0.46, 0.5, 0.6);
        code = mod(col + floor(uv.y / cs.y), 2.0) < 0.5 ? 111.0 : 56.0;
    }
    vec3 rgb = tint * p_steel * lit;
    if (max(rgb.r, max(rgb.g, rgb.b)) < 0.03) return vec4(0.0, 0.0, 0.0, 32.0);
    return vec4(rgb, code);
}
