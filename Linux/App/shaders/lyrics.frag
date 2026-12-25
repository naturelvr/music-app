#version 440
// The lyrics melt into a blur at the top and the bottom, and fade there.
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
    float fade = clamp((y - 6.0) / 104.0, 0.0, 1.0) * clamp((up - 14.0) / 116.0, 0.0, 1.0);
    float soft = max(clamp((96.0 - y) / 76.8, 0.0, 1.0), clamp((120.0 - up) / 90.0, 0.0, 1.0));
    vec4 colour = texture(source, qt_TexCoord0);
    if (soft > 0.0 && fade > 0.0) {
        // Gauss, 3 points wide.
        vec4 sum = vec4(0.0);
        float all = 0.0;
        for (int i = -4; i <= 4; i++) for (int j = -4; j <= 4; j++) {
            float weight = exp(-float(i * i + j * j) * 1.5 * 1.5 / 18.0);
            sum += texture(source, qt_TexCoord0 + vec2(i, j) * 1.5 / size) * weight;
            all += weight;
        }
        colour = mix(colour, sum / all, soft);
    }
    fragColor = colour * (fade * qt_Opacity);
}
