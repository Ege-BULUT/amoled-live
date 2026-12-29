// Light that bright characters throw around them: a blurred copy of the grid with one
// texel per 2 x 1 characters. So small that its cost does not show up in a measurement.
void main() {
    vec2 grid = vec2(textureSize(sampler2D(al_c, al_s), 0));
    vec2 at = gl_FragCoord.xy * vec2(2.0, 1.0);
    vec3 sum = vec3(0.0);
    float all = 0.0;
    // Samples lie between four characters, so 49 of them read 196.
    for (int y = -3; y <= 3; y++) {
        for (int x = -3; x <= 3; x++) {
            vec2 o = vec2(float(x), float(y));
            float w = exp(-dot(o, o) * 0.24);
            vec3 c = textureLod(sampler2D(al_c, al_s), (at + o * vec2(3.6, 1.8)) / grid, 0.0).rgb;
            // Only what is really bright gives light: dim stone does not.
            sum += w * c * smoothstep(0.35, 0.95, max(c.r, max(c.g, c.b)));
            all += w;
        }
    }
    al_out = vec4(sqrt(sum / all), 1.0); // the root keeps dim steps apart in 8 bits
}
