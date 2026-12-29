// Row 0: 0 = seconds to the next shot, next slot, count, born. 1 and 2 = age of each engine's last shot.
// Row 1: shots, as target x, target y, age, engine.
vec4 state(int x, int y) {
    vec4 head = mem(0, 0);
    vec2 ages = vec2(mem(1, 0).x, mem(2, 0).x) + u_dt;
    if (head.w < 0.5) {
        head = vec4(0.4, 0.0, 0.0, 1.0);
        ages = vec2(9.0, 8.0);
        if (y == 1) return vec4(0.0, 0.0, 99.0, 0.0);
    }
    float wait = head.x - u_dt;
    float who = ages.x >= ages.y ? 0.0 : 1.0;
    bool ready = max(ages.x, ages.y) > 1.2;
    bool clicked = u_click_age < u_dt;
    bool fire = clicked || (wait <= 0.0 && ready);

    vec2 aim = to_world(u_click);
    if (!clicked) {
        float seed = head.z * 1.37 + floor(u_time);
        aim = vec2(mix(0.55, 1.68, hash1(seed)), mix(-0.5, 0.3, hash1(seed + 4.0)));
    }
    // A pot cannot stop in the air or under the ground.
    aim.y = clamp(aim.y, land(aim.x), max(land(aim.x), rampart(aim.x)));

    if (y == 0) {
        if (x == 0) return vec4(fire ? p_every * (0.8 + 0.4 * hash1(head.z)) : wait, fire ? mod(head.y + 1.0, float(SHOTS)) : head.y, head.z + (fire ? 1.0 : 0.0), 1.0);
        if (x == 1) return vec4(fire && who < 0.5 ? 0.0 : ages.x, 0.0, 0.0, 0.0);
        if (x == 2) return vec4(fire && who > 0.5 ? 0.0 : ages.y, 0.0, 0.0, 0.0);
    }
    if (y == 1 && x < SHOTS) {
        if (fire && x == int(head.y)) return vec4(aim, 0.0, who);
        vec4 shot = mem(x, 1);
        return vec4(shot.xy, min(shot.z + u_dt, 99.0), shot.w);
    }
    return vec4(0.0);
}
