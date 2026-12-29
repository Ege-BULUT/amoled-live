
void main() {
    vec4 c = cell(al_uv(G[3].xy + gl_FragCoord.xy * G[3].zw));
    al_out = vec4(clamp(c.rgb, 0.0, 1.0), clamp(floor(c.a + 0.5), 32.0, 126.0) / 255.0);
}
