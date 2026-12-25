#version 440
// A long name with soft edges left and right.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float leftEdge;
    float rightEdge;
    float across;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    float x = qt_TexCoord0.x * across;
    float shown = clamp((across - x) / rightEdge, 0.0, 1.0);
    if (leftEdge > 0.0) shown *= clamp(x / leftEdge, 0.0, 1.0);
    fragColor = texture(source, qt_TexCoord0) * (shown * qt_Opacity);
}
