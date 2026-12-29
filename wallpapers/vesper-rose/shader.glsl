const float TAU = 6.2831853;

// Glass-maker's palette: ruby, cobalt, gold, bottle green, violet, pale blue.
vec3 pot(float h) {
    if (h < 0.24) return vec3(0.95, 0.07, 0.13);
    if (h < 0.52) return vec3(0.07, 0.2, 1.0);
    if (h < 0.66) return vec3(1.0, 0.66, 0.1);
    if (h < 0.78) return vec3(0.05, 0.62, 0.28);
    if (h < 0.9) return vec3(0.55, 0.12, 0.85);
    return vec3(0.45, 0.8, 1.0);
}
// rgb of the pane, a: distance to the nearest lead, negative inside stone.
vec4 glass(vec2 p) {
    float r = length(p);
    float a = atan(p.y, p.x) / TAU + 0.5;
    float lead = 1.0;
    float seed = 0.0;
    if (r < 0.15) {
        // Hub: six lobes.
        float k = a * 6.0;
        vec2 c = vec2(cos((floor(k) + 0.5) / 6.0 * TAU - TAU * 0.5), sin((floor(k) + 0.5) / 6.0 * TAU - TAU * 0.5));
        float lobe = length(p - c * 0.085) - 0.048;
        lead = max(-lobe, 0.04 - r);
        seed = r < 0.05 ? 5.0 : 11.0 + mod(floor(k), 2.0);
    } else if (r < 0.52) {
        // Twelve long lights with pointed ends.
        float k = a * 12.0;
        float id = floor(k);
        float across = (fract(k) - 0.5) * r * TAU / 12.0;
        float s = (r - 0.165) / 0.345;
        float width = r * TAU / 24.0 * 0.86 * min(1.0, 2.6 * sqrt(max(0.0, 1.0 - s)) * min(1.0, s * 5.0 + 0.3));
        lead = width - abs(across);
        float band = floor(s * 4.0);
        lead = min(lead, min(fract(s * 4.0), 1.0 - fract(s * 4.0)) * 0.086);
        seed = 20.0 + band * 3.0 + mod(id, 2.0);
    } else if (r < 0.86) {
        // Outer ring: twenty-four round lights, and what is left between them.
        float k = a * 24.0;
        float id = floor(k);
        float mid = (id + 0.5) / 24.0 * TAU - TAU * 0.5;
        float ring = 0.665;
        vec2 c = vec2(cos(mid), sin(mid)) * ring;
        float q = length(p - c);
        float round_light = 0.078 - q;
        float edge = min(r - 0.54, 0.845 - r);
        float side = (0.5 - abs(fract(k) - 0.5)) * r * TAU / 24.0;
        if (round_light > 0.0) {
            lead = min(round_light, abs(q - 0.036));
            seed = q < 0.036 ? 60.0 + mod(id, 3.0) : 70.0 + mod(id, 4.0);
        } else {
            lead = min(-round_light, min(edge, side));
            if (r > ring) return vec4(pot(mod(id, 2.0) < 0.5 ? 0.7 : 0.4), lead);
            seed = 90.0 + mod(id, 3.0);
        }
    } else {
        return vec4(0.0, 0.0, 0.0, -1.0);
    }
    return vec4(pot(hash1(seed + 1.7)), lead);
}
float sunlight(vec2 p, vec2 sun) {
    float d = length(p - sun);
    return 0.3 + 1.05 * exp(-d * d * 1.9);
}

// The side windows, which only show on a very wide screen. Same result as glass().
vec4 lancet(vec2 p) {
    float w = p.y < 0.3 ? 0.17 - abs(p.x) : 0.34 - length(vec2(abs(p.x) + 0.17, p.y - 0.3));
    w = min(w, p.y + 0.45);
    if (w < 0.0) return vec4(0.0, 0.0, 0.0, -1.0);
    vec2 round_light = vec2(p.x, mod(p.y + 0.45, 0.25) - 0.125);
    float q = length(round_light) - 0.085;
    vec2 d = vec2(p.x + p.y * 0.6, p.x - p.y * 0.6) / 0.1;
    vec2 f = 0.5 - abs(fract(d) - 0.5);
    float lead = q < 0.0 ? -q : min(q, min(f.x, f.y) * 0.08);
    float seed = q < 0.0 ? 60.0 + mod(floor((p.y + 0.45) / 0.25), 3.0) : 90.0 + mod(floor(d.x) + floor(d.y), 3.0);
    return vec4(pot(hash1(seed + 1.7)), min(lead, w));
}
// Clouds drift past outside, so the glass brightens and dulls in slow patches.
float clouds(vec2 p) { return 0.6 + 0.6 * smoothstep(0.2, 0.75, noise(p * 1.5 - vec2(u_time * 0.07, u_time * 0.01))); }

vec4 cell(vec2 uv) {
    // The window hangs high and left; its colours land on the floor to the right.
    bool wide = view().x > 1.2;
    vec2 hang = wide ? vec2(-0.42, 0.12) : vec2(0.0, 0.32);
    vec2 p = uv - hang;
    float day = u_time * 0.035 * p_hours;
    vec2 sun = vec2(-0.75 * cos(day), 0.62 * sin(day * 0.83 + 0.7));
    vec2 land = wide ? vec2(hang.x + 1.25 + 0.35 * cos(day), -0.78 + 0.05 * sin(day)) : vec2(-0.3 * sun.x, -1.25);
    vec2 cs = cell_size();
    float r = length(p);
    vec3 masonry = vec3(0.55, 0.52, 0.6);

    vec4 g = glass(p);
    if (g.a > 0.0085 * p_lead) {
        // Hand-blown: seeds, streaks and uneven thickness.
        float streak = 0.72 + 0.5 * noise(p * vec2(34.0, 9.0) + 3.0);
        float lit = sunlight(p, sun) * streak * clouds(p);
        vec3 rgb = g.rgb * lit * 1.15 + p_sun * pow(max(lit - 0.72, 0.0), 1.5) * 0.5;
        return vec4(rgb, ramp(0.45 + 0.6 * lit));
    }
    if (r < 0.98) {
        // Stone tracery, seen from the dark side: two mouldings and the joints between the blocks.
        if (r < 0.86) return vec4(0.0, 0.0, 0.0, 32.0);
        vec2 dir = p / r;
        vec2 along = vec2(-dir.y, dir.x) * 0.02;
        float near = 0.14 + 0.3 * sunlight(p, sun);
        for (int i = 0; i < 2; i++) {
            vec2 c = hang + dir * (i == 0 ? 0.885 : 0.955);
            if (on_line(uv, c - along, c + along)) return vec4(masonry * near, line_code(uv, c - along, c + along));
        }
        float joint = fract(atan(p.y, p.x) / TAU * 32.0);
        if (r > 0.885 && r < 0.955 && min(joint, 1.0 - joint) * r * TAU / 32.0 < cs.x * 0.6) return vec4(masonry * near * 0.8, stroke(p));
        return vec4(0.0, 0.0, 0.0, 32.0);
    }

    // The patch of coloured light on the floor, stretched and drifting with the sun.
    vec2 f = uv - land;
    f = vec2(f.x + f.y * 1.4, f.y * 3.1) * 1.15;
    // Flagstone joints.
    float slab = min(fract((uv.x + uv.y * 1.6) * 3.2), fract(uv.y * 7.0)) < 0.09 ? 0.35 : 1.0;
    if (length(f) < 0.86) {
        vec2 q = vec2(-f.x, f.y);
        vec4 s = glass(q);
        if (s.a > 0.004) {
            float dust = 0.7 + 0.3 * noise(uv * 21.0);
            float fade = smoothstep(0.86, 0.3, length(f)) * sunlight(q, sun) * clouds(q);
            return vec4(s.rgb * fade * 1.35 * dust * slab, ramp(0.3 + 0.7 * fade));
        }
    }

    // The shaft between the two. Each streak has the colour of the pane it came through.
    vec2 id = floor(uv / cs + 0.01);
    vec2 way = land - hang;
    float along = dot(uv - hang, way) / dot(way, way);
    vec2 side = normalize(vec2(-way.y, way.x));
    float off = dot(uv - hang, side) / mix(0.86, wide ? 0.46 : 0.62, along);
    float over = uv.y - land.y; // it lands on the floor, not below it
    if (along > 0.0 && over > 0.0 && abs(off) < 1.0) {
        vec2 q = side * off * 0.86;
        vec4 s = glass(q);
        float air = smoothstep(1.0, 0.75, abs(off)) * smoothstep(0.0, 0.25, over) * (0.45 + 0.55 * sunlight(q, sun)) * clouds(q) * (0.6 + 0.6 * noise(vec2(off * 24.0, along * 2.0 - u_time * 0.05)));
        vec3 rgb = mix(s.rgb, p_sun, 0.35) * air * 0.42 * step(0.004, s.a);
        float mote = hash2(floor((uv + vec2(u_time * 0.012, u_time * 0.02)) / cs));
        if (mote > 0.985) return vec4(mix(s.rgb, p_sun, 0.6) * air * (0.45 + 0.4 * sin(u_time * 1.4 + mote * 900.0)), mote > 0.996 ? 42.0 : 46.0);
        float l = max(rgb.r, max(rgb.g, rgb.b)) * (0.7 + 0.6 * hash2(id));
        if (l > 0.08) return vec4(rgb, l < 0.13 ? 46.0 : l < 0.2 ? 58.0 : stroke(way));
    }

    // Three screens see the rest of the west wall: a row of lancets, and what they throw on the floor.
    if (abs(uv.x) > 1.86) {
        float bay = floor((abs(uv.x) - 1.86) / 0.78);
        float middle = sign(uv.x) * (1.86 + 0.78 * (bay + 0.5));
        vec2 q = vec2(uv.x - middle, uv.y - 0.14);
        vec4 s = lancet(q);
        float dim = (0.3 + 0.7 * sunlight(vec2(clamp((uv.x - hang.x) * 0.2, -0.9, 0.9), q.y), sun)) * clouds(uv);
        if (s.a > 0.0085 * p_lead) {
            float lit = dim * (0.7 + 0.5 * noise(q * vec2(34.0, 9.0)));
            return vec4(s.rgb * lit * 0.8, ramp(0.4 + 0.5 * lit));
        }
        vec2 k = vec2(q.x + (uv.y + 0.8) * 1.4, (uv.y + 0.8) * 3.6);
        s = lancet(vec2(-k.x, k.y));
        if (s.a > 0.004) return vec4(s.rgb * dim * 0.5 * slab, ramp(0.3 + 0.4 * dim));
        // Wall shafts between the bays.
        float shaft = abs(abs(uv.x) - 1.86 - 0.78 * floor((abs(uv.x) - 1.86) / 0.78 + 0.5));
        if (shaft < 0.024 && shaft > 0.024 - cs.x && uv.y > -0.55) return vec4(masonry * 0.16 * (1.0 + 0.8 * dim), 124.0);
    }
    return vec4(0.0, 0.0, 0.0, 32.0);
}
