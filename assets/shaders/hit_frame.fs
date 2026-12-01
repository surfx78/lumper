#version 330

in vec2 fragTexCoord;
in vec4 fragColor;

uniform sampler2D texture0;
uniform vec4 colDiffuse;

uniform float u_invert;
uniform float u_chroma;
uniform float u_flash;
uniform vec2 u_center;
uniform vec2 u_resolution;

out vec4 finalColor;

void main() {
    vec2 uv = fragTexCoord;
    vec2 delta = uv - u_center;
    float dist = length(delta);
    vec2 dir = (dist > 0.0001) ? (delta / dist) : vec2(1.0, 0.0);

    /* Radial + horizontal chromatic aberration burst */
    vec2 px = 1.0 / max(u_resolution, vec2(1.0));
    float shift_px = u_chroma * (5.5 + dist * 7.0);
    vec2 off = (dir * 0.75 + vec2(0.25, 0.0)) * shift_px * px;

    float r = texture(texture0, uv + off).r;
    float g = texture(texture0, uv).g;
    float b = texture(texture0, uv - off).b;
    float a = texture(texture0, uv).a;

    vec3 col = vec3(r, g, b);

    /* 2-frame stark high-contrast impact inversion */
    if (u_invert > 0.01) {
        vec3 inv = vec3(1.0) - col;
        float luma = dot(inv, vec3(0.299, 0.587, 0.114));
        float stark = smoothstep(0.22, 0.78, luma);
        vec3 graphic = mix(vec3(0.02, 0.04, 0.10), vec3(0.96, 0.99, 1.0), stark);
        col = mix(col, mix(inv, graphic, 0.65), u_invert);
    }

    /* Brief directional impact flash */
    if (u_flash > 0.01) {
        float halo = clamp(1.0 - dist * 1.15, 0.0, 1.0);
        col += vec3(0.72, 0.94, 1.0) * (u_flash * (0.28 + 0.45 * halo));
    }

    finalColor = vec4(clamp(col, 0.0, 1.0), a) * colDiffuse * fragColor;
}