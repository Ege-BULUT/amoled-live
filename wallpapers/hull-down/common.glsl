// Camera and gun, shared by the traverse (state.glsl) and the picture.
const vec3 EYE = vec3(0.0, 0.42, 5.4);
const float LENS = 3.1;
const vec3 TRUNNION = vec3(0.0, 0.36, 0.0);

vec2 shift() { return view().x > 1.2 ? vec2(0.46, -0.2) : vec2(0.24, -0.3); }
float zoom() { return view().x > 1.2 ? 1.0 : 1.7; }
vec3 ray(vec2 uv) { return normalize(vec3((uv - shift()) * zoom(), -LENS)); }
vec2 project(vec3 p) { return (p.xy - EYE.xy) / (EYE.z - p.z) * LENS / zoom() + shift(); }
// Turret angle and gun elevation that lay the gun on a point of the screen.
vec2 lay(vec2 uv) {
    vec3 rd = ray(uv);
    vec3 d = EYE + rd * ((EYE.z - 0.75) / -rd.z) - TRUNNION;
    return vec2(clamp(atan(d.x, d.z), -1.4, 1.4), clamp(atan(d.y, length(d.xz)), -0.08, 0.32));
}
vec3 gun_dir(vec2 aim) { return vec3(sin(aim.x) * cos(aim.y), sin(aim.y), cos(aim.x) * cos(aim.y)); }
