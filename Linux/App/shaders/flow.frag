#version 440
// The big player's background: the softened cover, slowly folding into itself, from one song's colours to the next.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;   // seconds
    float mixed;  // 0: the song before, 1: this one
    float corner;
    vec2 size;
};
layout(binding = 1) uniform sampler2D before;
layout(binding = 2) uniform sampler2D after;

const float side = 64.0;

vec2 place(vec2 p) {
    p = mod(p, 2.0);
    p = mix(p, 2.0 - p, step(1.0, p));
    return (p * (side - 1.0) + 0.5) / side;
}

void main() {
    float w = 0.2 * time;
    float x = (qt_TexCoord0.x - 0.5) * size.x / size.y, y = qt_TexCoord0.y - 0.5, a;
    a = x + 0.24 * sin(2.1 * y + w * 1.3);        y += 0.24 * cos(1.9 * a - w * 1.05);       x = a;
    a = x + 0.19 * cos(3.3 * y - w * 0.9 + 1.7);  y += 0.19 * sin(2.9 * a + w * 1.2 + 0.6);  x = a;
    a = x + 0.11 * sin(5.1 * y + w * 0.75 + 4.0); y += 0.11 * cos(4.7 * a + w * 0.95 + 2.0); x = a;
    float turn = 0.6 * sin(w * 0.42), c = cos(turn), s = sin(turn);
    vec2 at = place(vec2(x * c - y * s, x * s + y * c) * 0.62
                    + vec2(0.5 + 0.25 * sin(w * 0.37 + 1.0), 0.5 + 0.25 * cos(w * 0.31)));
    vec3 colour = mix(texture(before, at).rgb, texture(after, at).rgb, mixed) * 0.55;
    // A grain of half a step, so slow changes show no rings.
    colour += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.0;

    float shown = 1.0;
    if (corner > 0.0) {
        vec2 d = abs((qt_TexCoord0 - 0.5) * size) - size * 0.5 + corner;
        float far = min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - corner;
        shown = clamp(0.5 - far / fwidth(qt_TexCoord0.x * size.x), 0.0, 1.0);
    }
    fragColor = vec4(colour, 1.0) * (shown * qt_Opacity);
}
