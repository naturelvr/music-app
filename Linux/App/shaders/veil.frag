#version 440
// The list under the search field: blurred, dark at the top, and gone at the lower edge.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    float y = qt_TexCoord0.y;
    float shown = (1.0 - clamp((y - 0.6) / 0.4, 0.0, 1.0));
    vec3 colour = texture(source, qt_TexCoord0).rgb * (1.0 - 0.8 * (1.0 - y));
    fragColor = vec4(colour, 1.0) * (shown * qt_Opacity);
}
