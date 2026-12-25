#version 440
// The big player's background: the softened cover, upside down, bent in place like a lava lamp, from one song's colours to the next.
// The bends are fitted to what was measured on the screen (LINUX.md, 18).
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

// Three numbers from -1 to 1 for a point of the lattice.
vec3 slope(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yzx + 33.33);
    return fract((p.xxy + p.yzz) * p.zyx) * 2.0 - 1.0;
}

// Two soft noises at once, from slopes on a lattice; the third coordinate is the time.
vec2 noise(vec3 p) {
    vec3 cell = floor(p), f = p - cell, e = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    vec2 sum = vec2(0.0);
    for (int i = 0; i < 8; i++) {
        vec3 corner = vec3(float(i & 1), float((i >> 1) & 1), float(i >> 2)), d = f - corner, w = mix(1.0 - e, e, corner);
        sum += w.x * w.y * w.z * vec2(dot(slope(cell + corner), d), dot(slope(cell + corner + vec3(57.0, 113.0, 31.0)), d));
    }
    return sum;
}

void main() {
    // Where on the cover: every part is pushed about on its own, a fifth of the cover far; nothing turns or drifts away.
    vec2 p = vec2(qt_TexCoord0.x * size.x / size.y, qt_TexCoord0.y);
    vec2 bend = 0.7 * noise(vec3(p * 1.3 + vec2(3.7, 9.2), time * 0.18))
              + 0.2 * noise(vec3(p * 2.6 + vec2(21.3, 5.1), time * 0.25 + 40.0));
    vec2 at = place(vec2(qt_TexCoord0.x, 1.0 - qt_TexCoord0.y) + bend);
    vec3 colour = mix(texture(before, at).rgb, texture(after, at).rgb, mixed) * 0.6;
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
