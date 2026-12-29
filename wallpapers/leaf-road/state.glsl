// Lane 0 walks on top of the branch to the right, lane 1 hangs below and walks left.
// Row 0, 1: one ant per slot. x: way walked along the ring, y: speed, z: how long she has waited
// Row 2, 3: the road cut in 64 pieces. Way and number of the two ants nearest to each piece,
//           so that a character looks at two ants and never at the whole column.
// Slot 63, 4: length of the ring and number of ants this was made for.
// Slot 62, 4: where the pointer rests, and for how long.
vec4 state(int x, int y) {
    float round_trip = ring();
    float n = ants();
    vec4 made = mem(63, 4);
    bool fresh = abs(made.x - round_trip) > 0.001 || made.y != n;
    if (x == 63 && y == 4) return vec4(round_trip, n, 0.0, 1.0);

    vec4 hand = mem(62, 4);
    if (x == 62 && y == 4) return length(u_pointer - hand.xy) > 0.02 ? vec4(u_pointer, 0.0, 0.0) : vec4(hand.xy, min(hand.z + u_dt, 60.0), 0.0);

    if (y < 2 && float(x) < n) {
        vec4 me = mem(x, y);
        float room = round_trip / n;
        if (fresh) return vec4((float(x) + 0.22 * hash1(float(x + y * 40))) * room, 0.0, 0.0, 0.0);
        float gap = mod(mem(int(mod(float(x) + 1.0, n)), y).x - me.x, round_trip);
        // Hurry when the one ahead is far, slow down before running into her.
        float want = 0.13 * p_pace * clamp(1.0 + 1.3 * (gap / room - 1.0), 0.35, 1.9);
        float side = y == 0 ? 1.0 : -1.0;
        float at = side * (me.x - round_trip * 0.5);
        if (has_pointer()) {
            vec2 body = vec2(at, middle(at) + side * (thick(at) + 0.18));
            float clear = smoothstep(0.34, 0.58, length((to_scene(u_pointer) - body) * vec2(1.0, 0.8)));
            // A pointer left lying on the road would stop the whole ring for good.
            want *= mix(clear, 1.0, smoothstep(8.0, 10.0, hand.z));
        }
        want *= smoothstep(0.6, 0.72, gap);
        float speed = mix(me.y, want, 1.0 - exp(-u_dt * 6.0));
        float wait = speed < 0.02 ? min(me.z + u_dt, 5.0) : max(me.z - u_dt * 2.0, 0.0);
        return vec4(mod(me.x + speed * u_dt, round_trip), speed, wait, 0.0);
    }
    if (y == 2 || y == 3) {
        float here = (float(x) + 0.5) / 64.0 * round_trip;
        vec4 best = vec4(0.0, -1.0, 0.0, -1.0);
        vec2 off = vec2(99.0);
        for (int i = 0; i < MOST; i++) {
            if (float(i) >= n) break;
            float s = mem(i, y - 2).x;
            float d = abs(mod(s - here + round_trip * 0.5, round_trip) - round_trip * 0.5);
            if (d < off.x) { off.y = off.x; best.zw = best.xy; off.x = d; best.xy = vec2(s, float(i)); }
            else if (d < off.y) { off.y = d; best.zw = vec2(s, float(i)); }
        }
        return best;
    }
    return vec4(0.0);
}
