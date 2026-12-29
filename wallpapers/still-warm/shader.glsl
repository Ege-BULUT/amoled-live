const float ASPECT = 1411.0 / 1120.0;

vec3 paint(vec2 p) { // p: -1 to 1 across the canvas
    if (abs(p.x) > 1.0 || abs(p.y) > 1.0) return vec3(0.0);
    vec2 cover = vec2(view().x, view().y / ASPECT);
    float k = max(cover.x, cover.y);
    return layer(0, p * vec2(k, k * ASPECT)).rgb;
}

vec3 wallpaper(vec2 uv) {
    bool tall = view().x < view().y;
    float h = tall ? p_size * ASPECT * 1.18 : p_size;
    vec2 centre = tall ? vec2(0.0, 0.12) : vec2(p_side * view().x, h * 0.93 - 1.0);
    vec2 p = (uv - centre) / vec2(h / ASPECT, h);
    if (abs(p.x) > 1.03 || abs(p.y) > 1.03) return vec3(0.0);

    vec4 candle = mem(0, 0);
    vec2 to = uv - candle.xy;
    float near = exp(-dot(to, to) * 7.0);
    // Stems bend, the table and the vase do not.
    float free = smoothstep(-0.55, 0.35, p.y) * (0.35 + 0.65 * smoothstep(0.0, 0.8, length(p - vec2(0.0, -0.35))));
    vec2 sway = vec2(noise(p * 1.7 + vec2(u_time * 0.33, 0.0)) - 0.5, (noise(p * 1.9 + vec2(4.0, u_time * 0.27)) - 0.5) * 0.6);
    p -= free * (sway * 0.020 * p_wind + near * clamp(candle.zw * 0.012, -0.035, 0.035));

    vec3 c = paint(p);
    float level = dot(c, vec3(0.3, 0.55, 0.15));
    if (level < 0.004) return vec3(0.0);
    float e = 1.6 / 560.0;
    vec2 slope = vec2(dot(paint(p + vec2(e, 0.0)), vec3(0.3, 0.55, 0.15)), dot(paint(p + vec2(0.0, e / ASPECT)), vec3(0.3, 0.55, 0.15))) - level;
    // Relief shows near the flame, where the light comes in low.
    vec3 n = normalize(vec3(-slope * (1.2 + 2.8 * near), 1.0));

    float out_age = mem(1, 0).x;
    float burning = max(smoothstep(0.35, 0.0, out_age), smoothstep(1.4, 3.6, out_age));
    float flicker = 0.92 + 0.08 * noise(vec2(u_time * 5.0, 3.0)) + 0.05 * (noise(vec2(u_time * 1.3, 8.0)) - 0.5);
    vec3 l = vec3(-to, 0.30);
    float d2 = dot(l, l);
    l /= sqrt(d2);
    float lamp = max(dot(n, l), 0.0) / (1.0 + d2 * d2 / pow(p_reach, 4.0)) * flicker;
    float shine = pow(max(dot(n, normalize(l + vec3(0.0, 0.0, 1.0))), 0.0), 60.0) / (1.0 + d2 * 9.0);
    vec3 light = p_flame * lamp * 2.7 + vec3(0.62, 0.74, 1.0) * p_dusk * (0.6 + 0.4 * n.y);
    c = c * light + p_flame * shine * level * 0.35;
    // The table ends in the dark, not at the edge of the canvas.
    vec2 rim = smoothstep(vec2(1.0), vec2(0.80, 0.90), abs(p));
    c *= burning * mix(rim.x * rim.y, 1.0, smoothstep(-0.5, -0.3, p.y));
    c = c / (1.0 + 0.28 * c);
    return max(c - 0.008, 0.0);
}
