
// Turns any pixel wallpaper into ASCII: one evaluation per character.
void main() {
    vec3 c = clamp(wallpaper(al_uv(G[3].xy + gl_FragCoord.xy * G[3].zw)), 0.0, 1.0);
    float top = max(c.r, max(c.g, c.b));
    al_out = vec4(c / max(top, 0.001) * (0.35 + 0.65 * top), ramp(top) / 255.0);
}
