vec3 wallpaper(vec2 uv) {
    vec3 c = media(uv);
    float grey = dot(c, vec3(0.299, 0.587, 0.114));
    c = mix(vec3(grey), c, p_color);
    c = (c - 0.5) * p_contrast + 0.5;
    // Everything under the black point switches its pixels off.
    c = max(c - p_black, 0.0) / (1.0 - p_black);
    return c * p_gain;
}
