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
            seed = r > ring ? 80.0 + mod(id, 2.0) : 90.0 + mod(id, 3.0);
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

vec4 cell(vec2 uv) {
    // The window hangs high and left; its colours land on the floor to the right.
    vec2 hang = view().x > 1.2 ? vec2(-0.42, 0.12) : vec2(0.0, 0.32);
    vec2 p = uv - hang;
    float day = u_time * 0.035 * p_hours;
    vec2 sun = vec2(-0.75 * cos(day), 0.62 * sin(day * 0.83 + 0.7));
    vec2 cs = cell_size();
    float r = length(p);

    vec4 g = glass(p);
    if (g.a > 0.0085 * p_lead) {
        // Hand-blown: seeds, streaks and uneven thickness.
        float streak = 0.72 + 0.5 * noise(p * vec2(34.0, 9.0) + 3.0);
        float cloud = 0.75 + 0.35 * noise(p * 1.6 - vec2(u_time * 0.05, 0.0));
        float lit = sunlight(p, sun) * streak * cloud;
        vec3 rgb = g.rgb * lit * 1.15 + p_sun * pow(max(lit - 0.72, 0.0), 1.5) * 0.7;
        return vec4(rgb, ramp(0.45 + 0.6 * lit));
    }
    if (r < 0.95) {
        // Stone tracery, seen from the dark side: a hint of its curve and no more.
        float moulding = smoothstep(0.86, 0.9, r) * smoothstep(0.95, 0.91, r);
        float near = sunlight(p, sun) * 0.3 + moulding * 0.2;
        vec2 tangent = vec2(-p.y, p.x);
        bool rim = r > 0.86 && r < 0.95;
        return vec4(vec3(0.55, 0.52, 0.6) * near, rim ? line_code(uv, uv, uv + tangent) : 32.0);
    }

    // The patch of coloured light on the floor, stretched and drifting with the sun.
    vec2 f = uv - vec2(hang.x + 1.25 + 0.35 * cos(day), -0.78 + 0.05 * sin(day));
    if (view().x <= 1.2) f = uv - vec2(-0.3 * sun.x, -1.25);
    f = vec2(f.x + f.y * 1.4, f.y * 3.1) * 1.15;
    if (length(f) < 0.86) {
        vec4 s = glass(vec2(-f.x, f.y));
        if (s.a > 0.004) {
            float dust = 0.7 + 0.3 * noise(uv * 21.0);
            float fade = smoothstep(0.86, 0.3, length(f)) * sunlight(vec2(-f.x, f.y), sun);
            vec3 rgb = s.rgb * fade * 1.2 * dust;
            // Flagstone joints.
            float slab = min(fract((uv.x + uv.y * 1.6) * 3.2), fract(uv.y * 7.0));
            return vec4(rgb * (slab < 0.09 ? 0.35 : 1.0), ramp(0.3 + 0.7 * fade));
        }
    }
    // Dust in the beam between the two.
    vec2 a = hang;
    vec2 b = view().x > 1.2 ? vec2(hang.x + 1.25 + 0.35 * cos(day), -0.78) : vec2(-0.3 * sun.x, -1.25);
    float along = clamp(dot(uv - a, b - a) / dot(b - a, b - a), 0.0, 1.0);
    float off = length(uv - mix(a, b, along));
    vec2 id = floor((uv + vec2(u_time * 0.012, u_time * 0.02)) / cs);
    float mote = hash2(id);
    if (along > 0.0 && along < 1.0 && off < 0.62 && mote > 0.986) {
        float tw = 0.5 + 0.5 * sin(u_time * 1.4 + mote * 900.0);
        return vec4(p_sun * tw * 0.4 * smoothstep(0.62, 0.1, off), 46.0);
    }
    return vec4(0.0, 0.0, 0.0, 32.0);
}
