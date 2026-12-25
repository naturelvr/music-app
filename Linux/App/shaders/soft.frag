#version 440
// The blurred cover: its upper part, stretched, with round corners.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float fadeStart; // share of the height; 1: no soft edge
    vec2 size;
    vec2 part;       // share of the picture that shows, across and down
    vec4 corners;
    float shownRows; // the upper share of the picture that shows
};
layout(binding = 1) uniform sampler2D source;

float inside(vec2 p) {
    vec2 q = p - size * 0.5;
    float r = q.x < 0.0 ? (q.y < 0.0 ? corners.x : corners.w) : (q.y < 0.0 ? corners.y : corners.z);
    if (r <= 0.0) return 1.0;
    vec2 d = abs(q) - size * 0.5 + r;
    float far = min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - r;
    return clamp(0.5 - far / fwidth(p.x), 0.0, 1.0);
}

void main() {
    vec4 colour = texture(source, vec2(qt_TexCoord0.x, qt_TexCoord0.y * shownRows));
    float fade = fadeStart < 1.0 ? 1.0 - clamp((qt_TexCoord0.y - fadeStart) / (1.0 - fadeStart), 0.0, 1.0) : 1.0;
    fragColor = colour * (fade * inside(qt_TexCoord0 * size) * qt_Opacity);
}
