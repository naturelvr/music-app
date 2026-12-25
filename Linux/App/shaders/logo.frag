#version 440
// A small picture on black, made from a big one: many samples for each pixel, mixed as light, so slanted edges are smooth.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // One pixel of the screen, as a part of the picture.
    float pixel;
};
layout(binding = 1) uniform sampler2D source;

void main()
{
    const int count = 8;
    vec3 light = vec3(0);
    for (int x = 0; x < count; x++)
        for (int y = 0; y < count; y++)
            light += pow(texture(source, qt_TexCoord0 + ((vec2(x, y) + 0.5) / float(count) - 0.5) * pixel).rgb, vec3(2.2));
    fragColor = vec4(pow(light / float(count * count), vec3(1.0 / 2.2)), 1) * qt_Opacity;
}
