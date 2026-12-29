
float al_hash(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
void main() {
    vec2 frag = gl_FragCoord.xy + G[4].zw;
    vec3 c = clamp(wallpaper(al_uv(frag)), 0.0, 1.0) * al_fade();
    // Dither hides banding in dark gradients. Near-black pixels stay fully off.
    float lit = step(1.5 / 255.0, max(c.r, max(c.g, c.b)));
    c += (al_hash(frag) + al_hash(frag + 17.0) - 1.0) / 255.0;
    al_out = vec4(clamp(c, 0.0, 1.0) * lit, 1.0);
}
