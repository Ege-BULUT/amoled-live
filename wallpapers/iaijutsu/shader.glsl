vec2 pick(vec2 a, vec2 b) { return a.x < b.x ? a : b; }
// x: distance, y: 1 iron, 2 laced plates, 3 gold, 4 face mask, 5 mail, 6 breastplate, 7 glove, 8 cord.
// Laced plates add how far down its own plate a point is, 0 to 1.
vec2 armour(vec3 p, vec4 hands) {
    vec3 m = vec3(abs(p.x), p.y, p.z);
    vec2 d = vec2(1.0, 0.0);
    float f = 0.0;
    // Rays run almost level, so each height only needs the parts that are there.
    if (p.y > 0.3) {
        d = vec2(max(sd_ellipsoid(p - vec3(0.0, 0.4, 0.0), vec3(0.265, 0.27, 0.3)), 0.37 - p.y), 1.0);
        d = pick(d, vec2(sd_ellipsoid(p - vec3(0.0, 0.385, 0.2), vec3(0.25, 0.028, 0.2)), 1.0));
        // The crest stands on the brow.
        vec3 h = vec3(m.x, m.y, (p.z - 0.27) * 0.55);
        float horn = min(sd_capsule(h, vec3(0.03, 0.44, 0.0), vec3(0.19, 0.62, 0.0), 0.034), sd_capsule(h, vec3(0.19, 0.62, 0.0), vec3(0.27, 0.95, 0.0), 0.027));
        d = pick(d, vec2(min(horn, sd_ellipsoid(p - vec3(0.0, 0.455, 0.29), vec3(0.06, 0.06, 0.03))), 3.0));
    }
    if (p.y > -0.17 && p.y < 0.5) {
        // Neck guard: four flared plates, open at the face, the front corners turned back.
        float k = clamp((p.y - 0.03) / 0.35, 0.0, 1.0);
        f = 1.0 - fract(k * 4.0);
        float neck = max(abs(length(p.xz) - mix(0.52, 0.29, k) - 0.03 * f) - 0.014, max(max(p.y - 0.38, 0.03 - p.y), p.z - 0.17));
        d = pick(d, vec2(neck * 0.65, 2.0 + 0.99 * f));
        d = pick(d, vec2(sd_ellipsoid(m - vec3(0.325, 0.35, 0.17), vec3(0.08, 0.085, 0.03)), 3.0));
        float mask = sd_ellipsoid(p - vec3(0.0, 0.19, 0.07), vec3(0.165, 0.225, 0.19));
        d = pick(d, vec2(smin(mask, sd_ellipsoid(p - vec3(0.0, 0.215, 0.265), vec3(0.032, 0.065, 0.04)), 0.05), 4.0));
        // Throat guard.
        f = fract((0.02 - p.y) / 0.056);
        d = pick(d, vec2(sd_box3(p - vec3(0.0, -0.062, 0.2), vec3(0.13 - 0.35 * p.y, 0.08, 0.02 + 0.014 * f), 0.01) * 0.8, 2.0 + 0.99 * f));
    }
    if (p.y < 0.06) {
        // Cuirass: a plain breastplate, then hoops, a cord at the waist, and the skirt.
        float w = 0.3 + 0.1 * smoothstep(-0.78, -0.3, p.y) + 0.42 * max(-0.76 - p.y, 0.0);
        f = p.y > -0.31 ? 0.0 : fract((-0.31 - p.y) / 0.09);
        float hoop = (length(p.xz / vec2(w, w * 0.66)) - 1.0) * w * 0.66;
        d = pick(d, vec2(max(hoop - 0.02 * f, p.y + 0.13) * 0.8, p.y > -0.31 ? 6.0 : 2.0 + 0.99 * f));
        d = pick(d, vec2(length(vec2(hoop - 0.01, p.y + 0.745)) - 0.032, 8.0));
        // Shoulder boards hang from cords and lean outwards.
        vec3 s = m - vec3(0.57, -0.33, 0.03);
        s.xy = rot(0.16) * s.xy;
        f = fract((0.28 - s.y) / 0.094);
        d = pick(d, vec2(sd_box3(s, vec3(0.16, 0.28, 0.1 + 0.03 * f), 0.03) * 0.85, 2.0 + 0.99 * f));
    }
    if (p.y < -0.25) {
        // Arms, and both fists on the grip.
        d = pick(d, vec2(sd_capsule(m, vec3(0.5, -0.42, 0.03), vec3(0.46, -0.82, 0.2), 0.095), 5.0));
        vec3 fist = vec3(p.x > 0.0 ? hands.xy : hands.zw, 0.47);
        d = pick(d, vec2(sd_capsule(p, vec3(0.46 * sign(p.x), -0.82, 0.2), fist, 0.066) * 0.9, 5.0));
        d = pick(d, vec2(min(length(p - vec3(hands.xy, 0.49)), length(p - vec3(hands.zw, 0.49))) - 0.074, 7.0));
    }
    return d;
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
    vec4 hands = vec4(hilt - chord * 0.045, hilt - chord * 0.145) * 0.93;
    if (u > -0.2 && u < 1.0) {
        float cells = off * length(nor / cs);
        float swing = smoothstep(0.0, 0.25, min(abs(age), 9.0)) * smoothstep(0.1, 0.6, since);
        if (abs(u) < 0.012 && abs(off) < 0.055) return vec4(p_gold * (0.5 + 0.5 * slash.x), 79.0);
        bool held = min(abs(u + 0.045), abs(u + 0.145)) < 0.036;
        if (u < 0.0 && !held && abs(cells) < 0.9) return vec4(p_lacing * (0.45 + 0.5 * slash.x), 88.0);
        if (u > 0.0 && abs(cells) < 0.55) {
            vec2 on = hilt + dir * u * len + nor * bow;
            return vec4(p_steel * (0.3 + 0.95 * gleam + 0.6 * slash.x) * swing, line_code(q, on, on + dir + nor * bow * 0.1));
        }
        // The flat of the blade fills up where the gleam is, so that it really shines.
        if (u > 0.0 && u < 0.97 && cells > 0.0 && cells < 1.6) return vec4(p_steel * (0.07 + 0.8 * gleam * gleam) * swing, gleam > 0.6 ? stroke(chord) : 46.0);
    }

    // A thin moon, off to the side it lights him from.
    vec2 sky = uv - (wide ? vec2(-0.8 * view().x, 0.56) : vec2(-0.55, 1.5));
    float disc = length(sky);
    if (disc < 0.13) {
        float thin = min(0.13 - disc, length(sky - vec2(0.055, -0.035)) - 0.122);
        if (thin > 0.0) return vec4(vec3(0.8, 0.9, 1.0) * min(0.45 + thin * 22.0, 1.0), thin > 0.024 ? 64.0 : thin > 0.01 ? 37.0 : 58.0);
    }

    // Outside this outline there is nothing of him to search for.
    float girth = q.y > 0.47 ? 0.34 : q.y > 0.0 ? 0.56 : 0.8;
    if (abs(q.x) > girth || q.y > 1.05) return vec4(0.0, 0.0, 0.0, 32.0);
    // Below the belt he goes back to the dark, whatever the light does.
    float sink = smoothstep(-1.12, -0.8, q.y);

    vec3 ro = vec3(0.0, 0.0, 4.2);
    vec3 rd = normalize(vec3(q, -4.0));
    float t = 3.5;
    vec2 hit = vec2(1.0, 0.0);
    for (int i = 0; i < 28; i++) {
        hit = armour(ro + rd * t, hands);
        if (hit.x < 0.008) break;
        t += hit.x;
        if (t > (q.y > 0.0 ? 4.72 : 4.45)) return vec4(0.0, 0.0, 0.0, 32.0);
    }
    if (hit.x > 0.02) return vec4(0.0, 0.0, 0.0, 32.0);
    vec3 p = ro + rd * t;
    vec2 e = vec2(1.0, -1.0) * 0.007;
    vec3 nrm = normalize(e.xyy * armour(p + e.xyy, hands).x + e.yyx * armour(p + e.yyx, hands).x + e.yxy * armour(p + e.yxy, hands).x + e.xxx * armour(p + e.xxx, hands).x);
    float open = clamp(armour(p + nrm * 0.12, hands).x / 0.1, 0.0, 1.0);
    // Three lights: the moon, the resting blade, and the cut, from the side it came from.
    float us = clamp(u, 0.0, 1.0);
    vec2 blade = hilt + dir * us * len - q;
    float rest = exp(-length(blade) * 3.6) * (0.15 + 0.8 * exp(-pow(us - gleam_at, 2.0) * 9.0));
    vec3 moon = normalize(vec3(-0.75, 0.5, 0.42));
    vec3 l1 = normalize(vec3((yours.x > mine.x ? -n : -way) * 0.8, 0.75));
    vec3 l2 = normalize(vec3(blade, 0.35));
    vec3 v = -rd;
    float key = 0.03 + 0.62 * max(dot(nrm, moon), 0.0) + 0.5 * pow(max(dot(nrm, normalize(moon + v)), 0.0), 26.0);
    float s1 = 0.1 + 0.9 * max(dot(nrm, l1), 0.0) + 1.3 * pow(max(dot(nrm, normalize(l1 + v)), 0.0), 30.0);
    float s2 = 0.06 + 0.9 * max(dot(nrm, l2), 0.0) + 0.7 * pow(max(dot(nrm, normalize(l2 + v)), 0.0), 20.0);
    float lit = (slash.x * 1.15 * s1 + rest * s2 + key * 0.95) * (0.25 + 0.75 * open) * sink;

    float col = floor(uv.x / cs.x);
    vec3 tint = vec3(0.6, 0.66, 0.78);
    float code = 58.0;
    float kind = floor(hit.y);
    if (kind < 1.5) {
        // Ribbed bowl: strokes run to the crown, rivets between.
        float rib = fract(atan(p.x, p.z + 0.05) * 3.6);
        vec2 up = vec2(-p.x, 0.68 - p.y + 0.05);
        code = p.y < 0.4 ? 61.0 : rib < 0.42 ? stroke(up) : 46.0;
        if (p.y >= 0.4 && rib >= 0.42 && fract(p.y * 13.0) < 0.3) code = 111.0;
        lit *= rib < 0.42 || p.y < 0.4 ? 1.3 : 0.6;
    } else if (kind < 2.5) {
        // Each plate: silk cords in pairs, darker where the plate above covers them, then a bare lacquered lip.
        float f = fract(hit.y);
        bool lip = f > 0.76;
        float cord = mod(col, 4.0);
        tint = lip ? vec3(0.62, 0.68, 0.84) : mix(p_lacing, vec3(1.0), 0.08);
        code = lip ? 61.0 : f > 0.55 ? (cord < 2.0 ? 88.0 : 46.0) : cord < 2.0 ? 124.0 : 58.0;
        lit *= lip ? 1.25 : (0.35 + 1.1 * f) * (cord < 2.0 ? 1.3 : 0.5);
        // The skirt hangs in separate panels.
        if (p.y < -0.76 && abs(fract(atan(p.x, p.z) * 1.15) - 0.5) > 0.44) lit *= 0.1;
    } else if (kind < 3.5) {
        tint = p_gold;
        lit = lit * 1.25;
        code = lit > 0.5 ? 64.0 : lit > 0.2 ? 37.0 : 43.0;
        // The turned-back corners are lacquer, with a gold rim and one small flower.
        float r = length(vec2(abs(p.x) - 0.325, p.y - 0.35));
        if (p.y < 0.44 && r < 0.055) {
            if (r > 0.02) { tint = vec3(0.4, 0.45, 0.6); code = 58.0; lit *= 0.5; }
            else code = 42.0;
        }
    } else if (kind < 4.5) {
        vec2 f = vec2(abs(p.x), p.y);
        // Brow, cheekbones and moustache stand out from the iron.
        lit *= 1.25;
        code = lit > 0.45 ? 37.0 : lit > 0.18 ? 42.0 : 45.0;
        if (sd_seg(f, vec2(0.045, 0.283), vec2(0.12, 0.3)) < 0.026) {
            // Eyes: wet, so they answer first.
            if (sd_seg(f, vec2(0.075, 0.287), vec2(0.09, 0.291)) < 0.013) return vec4(p_steel * min(0.35 + slash.x * 1.5, 1.0), 111.0);
            return vec4(0.0, 0.0, 0.0, 32.0);
        }
        if (sd_seg(f, vec2(0.02, 0.135), vec2(0.11, 0.1)) < 0.014) { code = 126.0; lit *= 1.9; }
        if (sd_seg(f, vec2(0.05, 0.225), vec2(0.125, 0.17)) < 0.011) { code = p.x < 0.0 ? 47.0 : 92.0; lit *= 0.45; }
        if (sd_seg(f, vec2(0.03, 0.315), vec2(0.13, 0.345)) < 0.014) { code = 61.0; lit *= 1.8; }
        if (sd_box(f - vec2(0.0, 0.07), vec2(0.075, 0.012)) < 0.0) { code = 87.0; lit *= 1.6; }
    } else if (kind < 5.5) {
        tint = vec3(0.46, 0.5, 0.6);
        code = mod(col + floor(uv.y / cs.y), 2.0) < 0.5 ? 111.0 : 56.0;
    } else if (kind < 6.5) {
        // Breastplate: dark lacquer with a gold edge, and the two cords it hangs from.
        tint = vec3(0.5, 0.55, 0.68);
        code = lit > 0.4 ? 61.0 : lit > 0.2 ? 45.0 : 46.0;
        if (p.y < -0.285) { tint = p_gold; code = 61.0; }
        if (abs(abs(p.x) - 0.2) < 0.022) { tint = p_lacing; code = 88.0; lit *= 1.4; }
    } else if (kind < 7.5) {
        tint = vec3(0.74, 0.76, 0.84);
        code = fract((p.x * 0.6 + p.y) * 26.0) < 0.35 ? 61.0 : 35.0;
    } else {
        tint = p_gold;
        code = mod(col, 3.0) < 1.0 ? 47.0 : 83.0;
    }
    vec3 rgb = tint * p_steel * lit;
    if (max(rgb.r, max(rgb.g, rgb.b)) < 0.03) return vec4(0.0, 0.0, 0.0, 32.0);
    return vec4(rgb, code);
}
