#version 440
// Soft edges at the top and the bottom.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float upper;
    float lower;
    float tall;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    float y = qt_TexCoord0.y * tall;
    float shown = clamp((tall - y) / lower, 0.0, 1.0) * (upper > 0.0 ? clamp(y / upper, 0.0, 1.0) : 1.0);
    fragColor = texture(source, qt_TexCoord0) * (shown * qt_Opacity);
}
