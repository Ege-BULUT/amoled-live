const float ECLIPSE = 14.0; // seconds
// Centre and radius of the Moon. On a tall screen it hangs in the upper half.
vec3 moon() {
    bool tall = view().x < view().y;
    return tall ? vec3(p_side * 0.9 - 0.3, 0.62, p_size * 0.9) : vec3(p_side * view().x, -0.06, p_size);
}
