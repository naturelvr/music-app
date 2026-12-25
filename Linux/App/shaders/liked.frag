#version 440
// The cover of Liked Songs: violet to blue to mint, from the top left, with round corners.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float corner;
    vec2 size;
};

void main() {
    float t = (qt_TexCoord0.x + qt_TexCoord0.y) * 0.5;
    vec3 colour = t < 0.62 ? mix(vec3(74.0, 31.0, 240.0), vec3(106.0, 125.0, 245.0), t / 0.62)
                           : mix(vec3(106.0, 125.0, 245.0), vec3(168.0, 230.0, 207.0), (t - 0.62) / 0.38);
    vec2 p = qt_TexCoord0 * size, d = abs(p - size * 0.5) - size * 0.5 + corner;
    float far = min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - corner;
    fragColor = vec4(colour / 255.0, 1.0) * (clamp(0.5 - far / fwidth(p.x), 0.0, 1.0) * qt_Opacity);
}
