// uv: 0,0 is the middle of the screen, the short side runs from -1 to 1.
vec3 wallpaper(vec2 uv) {
    float d = length(uv - 0.4 * vec2(cos(u_time * p_speed), sin(u_time * p_speed)));
    float glow = 0.02 / (d * d + 0.02) - 0.03;
    return p_tint * max(glow, 0.0);
}
