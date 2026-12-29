// Runs once per character. Return colour and a character code, 32 for nothing.
// uv: 0,0 is the middle of the screen, the short side runs from -1 to 1.
vec4 cell(vec2 uv) {
    float d = length(uv - 0.4 * vec2(cos(u_time * p_speed), sin(u_time * p_speed)));
    float light = exp(-d * d * 6.0);
    return vec4(p_tint * light, ramp(light));
}
