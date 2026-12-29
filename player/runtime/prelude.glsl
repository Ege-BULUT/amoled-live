#version 450
// Shared by every platform. Naga turns the assembled source into Metal, HLSL,
// SPIR-V and GLSL ES, so a shader that passes `amoled check` runs everywhere.
layout(set = 0, binding = 0) uniform Host {
    // w, h, time, day | pointer.xy, down, y-up | click.xy, click age, dt | grid offset, cell size | layers, paper, window offset
    vec4 G[5];
    vec4 P[16]; // one slot per manifest parameter
};
layout(set = 0, binding = 1) uniform texture2D al_a; // author passes: memory. glyph pass: grid
layout(set = 0, binding = 2) uniform texture2D al_b; // author passes: art.txt. glyph pass: font
layout(set = 0, binding = 3) uniform sampler al_s;
layout(set = 0, binding = 4) uniform texture2D al_c; // author passes: media frame or stacked layers. glyph pass: glow. glow pass: grid
layout(location = 0) out vec4 al_out;
#define u_resolution (G[0].xy)
#define u_time (G[0].z)
#define u_day (G[0].w)
#define u_pointer (G[1].xy)
#define u_down (G[1].z > 0.5)
#define u_click (G[2].xy)
#define u_click_age (G[2].z)
#define u_dt (G[2].w)

// Fade through black where the 4096 s clock wraps.
float al_fade() { return smoothstep(0.0, 1.0, min(G[0].z, 4096.0 - G[0].z)); }
vec2 al_uv(vec2 px) {
    if (G[1].w < 0.5) px.y = G[0].y - px.y;
    return (px * 2.0 - G[0].xy) / min(G[0].x, G[0].y);
}
