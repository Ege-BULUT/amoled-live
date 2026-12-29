// The only light is a weak beam that drifts over the web, or your pointer.
float light(vec2 p) {
    vec2 beam = HUB + vec2(0.62 * sin(u_time * 0.13), 0.5 * sin(u_time * 0.21 + 1.0));
    float a = length(p - beam);
    float b = length(p - u_pointer);
    return 0.28 + 1.05 * exp(-a * a * 3.2) + 0.9 * exp(-b * b * 12.0);
}

vec4 cell(vec2 uv) {
    vec4 body = mem(0, 0);
    vec2 cs = cell_size();
    vec3 rgb = vec3(0.0);
    float code = 32.0;

    // Silk trembles where she steps and where the pointer brushes it.
    vec2 p = uv;
    float shake = 0.006 * exp(-length(uv - u_pointer) * 7.0) + 0.02 * mem(2, 0).y * exp(-length(uv - body.xy) * 5.0);
    p += shake * vec2(sin(u_time * 19.0 + uv.y * 30.0), cos(u_time * 23.0 + uv.x * 30.0));

    vec4 w = web_at(p);
    vec2 d = p - HUB;
    float r = length(d);
    vec2 dir = d / max(r, 0.0001);
    float lit = light(uv);

    // Spokes. Every third one runs on to the edge of the screen and holds the web up.
    for (int k = 0; k < 2; k++) {
        float i = w.x + float(k);
        vec2 e = vec2(cos(spoke_angle(i)), sin(spoke_angle(i)));
        bool anchor = mod(mod(i, SPOKES), 3.0) < 0.5;
        float reach = anchor ? 9.0 : ring_radius(RINGS, spoke_reach(i));
        if (on_line(p, HUB + e * 0.02, HUB + e * reach)) {
            rgb = p_silk * lit * (w.z > RINGS ? 0.7 : 1.25);
            code = line_code(p, HUB, HUB + e);
        }
    }
    // Capture spiral. Missing pieces are where something once struggled.
    float ring = floor(w.z + 0.5);
    float torn = hash2(vec2(mod(w.x, SPOKES), ring));
    if (ring >= 0.0 && ring <= RINGS && (torn > 0.07 || ring > RINGS - 0.5)) {
        float miss = abs(r - ring_radius(ring, w.w));
        if (miss * length(dir / cs) < 0.52) {
            rgb = p_silk * lit * 0.72;
            vec2 near = HUB + dir * ring_radius(ring, w.w);
            code = line_code(p, near, near + vec2(-dir.y, dir.x));
            float bead = hash2(floor(uv / cs) + 0.5);
            if (bead < p_dew * 0.13) {
                float glint = pow(0.5 + 0.5 * sin(u_time * (0.6 + bead * 30.0) + bead * 900.0), 6.0);
                rgb = mix(p_silk, vec3(1.0), 0.6) * (lit * 1.3 + 0.5 * glint * lit);
                code = bead < p_dew * 0.05 ? 111.0 : 46.0;
            }
        }
    }
    // Threads she has spun since you started clicking.
    for (int i = 0; i < THREADS; i++) {
        vec4 s = mem(i, 1);
        bool live = mem(1, 0).z > 0.5 && i == int(mem(2, 0).x);
        if ((mem(i, 2).x > 0.5 || live) && on_line(p, s.xy, s.zw)) {
            rgb = p_silk * (lit + (live ? 0.35 : 0.1));
            code = line_code(p, s.xy, s.zw);
        }
    }

    // Legs: hip, raised knee, foot.
    vec2 q = turn(uv - body.xy, -body.z);
    if (length(q) < 0.46) {
        for (int i = 0; i < 8; i++) {
            vec4 foot = mem(i, 3);
            float t = smoothstep(0.0, 1.0, mem(i, 4).x);
            vec2 end = turn(mix(foot.zw, foot.xy, t) - body.xy, -body.z);
            vec2 rest = leg_rest(i);
            vec2 hip = vec2(rest.x * 0.13 + 0.03, sign(rest.y) * 0.02);
            vec2 knee = mix(hip, end, 0.45) + vec2(rest.x * 0.14, sign(rest.y) * 0.062);
            vec2 a = body.xy + turn(hip, body.z);
            vec2 b = body.xy + turn(knee, body.z);
            vec2 c = body.xy + turn(end, body.z);
            if (on_line(uv, a, b)) {
                rgb = vec3(0.95, 0.93, 1.0);
                code = line_code(uv, a, b);
            } else if (on_line(uv, b, c)) {
                rgb = vec3(0.7, 0.68, 0.76);
                code = line_code(uv, b, c);
            }
        }
        // Abdomen, waist and head: black lacquer, so mostly rim and one highlight.
        vec2 back = (q - vec2(-0.09, 0.0)) / vec2(0.098, 0.084);
        vec2 front = (q - vec2(0.045, 0.0)) / vec2(0.046, 0.04);
        float m = min(length(back), length(front));
        if (m < 1.0) {
            bool abdomen = length(back) < length(front);
            vec2 n = abdomen ? back : front;
            vec2 shine = turn(vec2(-0.32, 0.5), -body.z);
            float gloss = smoothstep(0.42, 0.0, length(n - shine));
            float rim = smoothstep(0.62, 1.0, m);
            float tone = 0.07 + 0.75 * rim + gloss;
            rgb = vec3(0.78, 0.76, 0.9) * (0.25 + 0.75 * tone);
            code = gloss > 0.35 ? 64.0 : rim > 0.25 ? 35.0 : 58.0;
            // Two triangles, tip to tip.
            if (abdomen && abs(back.x) < 0.56 && abs(back.y) < 0.06 + abs(back.x) * 0.72) {
                rgb = p_mark * (0.86 + 0.14 * sin(u_time * 1.7));
                code = 64.0;
            }
        }
    }
    return vec4(rgb, code);
}
