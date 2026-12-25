#version 440
// The lyrics melt into a blur at the top and the bottom, and fade there. At the top they are gone below the tabs, 36 points high.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    float y = qt_TexCoord0.y * size.y, up = size.y - y;
    float fade = clamp((y - 42.0) / 66.0, 0.0, 1.0) * clamp((up - 14.0) / 116.0, 0.0, 1.0);
    float high = clamp((116.0 - y) / 60.0, 0.0, 1.0), soft = max(high, clamp((120.0 - up) / 90.0, 0.0, 1.0));
    vec4 colour = texture(source, qt_TexCoord0);
    if (soft > 0.0 && fade > 0.0) {
        // Gauss, 3 points wide; at the top it grows from nothing to 6.
        float far = high > 0.0 ? 3.0 * high : 1.5;
        vec4 sum = vec4(0.0);
        float all = 0.0;
        for (int i = -4; i <= 4; i++) for (int j = -4; j <= 4; j++) {
            float weight = exp(-float(i * i + j * j) * 1.5 * 1.5 / 18.0);
            sum += texture(source, qt_TexCoord0 + vec2(i, j) * far / size) * weight;
            all += weight;
        }
        colour = high > 0.0 ? sum / all : mix(colour, sum / all, soft);
    }
    fragColor = colour * (fade * qt_Opacity);
}
