#version 440
// A word that is being sung. White up to the front, dim after its soft edge; the letters that rise glow
// (`LyricsValues.Letter`). The letters come in red, how high each one is in green.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float front; // in widths of the word
    float edge;
    float dim;
    float pad;  // room round the word
    float glow; // how far it reaches
    vec2 size;
};
layout(binding = 1) uniform sampler2D source;

float shown(float x) {
    return mix(1.0, dim, clamp(((x * size.x - pad) / (size.x - 2.0 * pad) - front) / edge, 0.0, 1.0));
}

void main() {
    float text = texture(source, qt_TexCoord0).a * shown(qt_TexCoord0.x);
    float light = 0.0, all = 0.0;
    for (int i = -4; i <= 4; i++) for (int j = -4; j <= 4; j++) {
        vec2 at = qt_TexCoord0 + vec2(i, j) * glow * 0.55 / size;
        float weight = exp(-float(i * i + j * j) * 0.55 * 0.55 / 2.0);
        light += texture(source, at).g * shown(at.x) * weight;
        all += weight;
    }
    light *= 0.55 / all;
    fragColor = vec4(text + light * (1.0 - text)) * qt_Opacity;
}
