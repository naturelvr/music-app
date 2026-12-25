#version 440
// A word that is being sung: white up to the front, dim after its soft edge.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float front; // in widths of the word
    float edge;
    float dim;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    float shown = mix(1.0, dim, clamp((qt_TexCoord0.x - front) / edge, 0.0, 1.0));
    fragColor = texture(source, qt_TexCoord0) * (shown * qt_Opacity);
}
