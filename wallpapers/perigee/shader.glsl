vec3 sky(vec2 uv) {
    vec2 g = uv * 9.0, id = floor(g);
    float h = hash2(id);
    if (h > p_stars * 0.5) return vec3(0.0);
    vec2 at = 0.2 + 0.6 * vec2(hash2(id + 7.1), hash2(id + 3.7));
    float d = length(g - id - at) * u_resolution.y / 18.0, size = 0.5 + 1.1 * pow(hash2(id + 1.3), 6.0);
    vec3 tone = mix(vec3(1.0, 0.8, 0.62), vec3(0.72, 0.84, 1.0), hash2(id + 5.9));
    return tone * smoothstep(size + 0.7, size - 0.3, d) * (0.25 + 0.75 * hash2(id + 9.2));
}

vec3 wallpaper(vec2 uv) {
    vec3 m = moon(), sun = mem(0, 0).xyz;
    vec2 p = (uv - m.xy) / m.z;
    float r = length(p), px = 2.0 / (u_resolution.y * m.z);
    // The lens smears a little of the lit edge over the black around it.
    float lit = max(dot(p / max(r, 0.001), normalize(sun.xy + 1e-4)), 0.0) * length(sun.xy);
    vec3 glow = p_light * exp(-max(r - 1.0, 0.0) * 26.0) * lit * lit * 0.16;
    if (r > 1.0 + px) {
        vec3 c = sky(uv) + glow;
        return max(c - 0.004, 0.0);
    }
    vec3 t = layer(0, p * 0.996 * max(view().x, view().y)).rgb;
    vec3 n = vec3(t.yz * 2.0 - 1.0, 0.0);
    n.z = sqrt(max(1.0 - dot(n.xy, n.xy), 0.0));
    vec3 round_n = vec3(p, sqrt(max(1.0 - r * r, 0.0)));
    float up = dot(n, sun), level = dot(round_n, sun);
    // Dust scatters light back the way it came, so a full Moon looks flat (Lommel-Seeliger).
    float shade = max(up, 0.0) / (max(up, 0.0) + max(round_n.z, 0.0) * 0.75 + 0.12);
    shade *= smoothstep(-0.05, 0.10, level);
    float ground = pow(t.x, 1.7) * 3.5;
    vec3 c = ground * shade * p_light * mix(vec3(0.88, 0.95, 1.06), vec3(1.05, 0.99, 0.91), smoothstep(0.32, 0.58, t.x));

    float age = mem(1, 0).x / ECLIPSE;
    if (age < 1.0) { // the Earth's shadow, red from all its sunsets
        float d = length(p - vec2(mix(-3.1, 3.1, age), mix(0.5, -0.35, age)));
        float dark = smoothstep(2.06, 1.94, d);
        vec3 red = mix(vec3(0.30, 0.035, 0.01), vec3(0.95, 0.30, 0.10), pow(clamp(d / 2.0, 0.0, 1.0), 3.0));
        red += vec3(0.10, 0.28, 0.40) * smoothstep(1.75, 1.98, d);
        // The shadow is lit from all sides, so the whole face shows in it.
        c = mix(c * smoothstep(1.6, 2.5, d + 0.35), ground * red * 0.55 * (0.35 + 0.65 * round_n.z), dark);
    }
    c = c / (1.0 + 0.35 * c);
    return max(c - 0.006, 0.0) * smoothstep(1.0 + px, 1.0 - px, r);
}
