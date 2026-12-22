#version 440
// Превью обоев HEX (HexFiles.qml): картинка сперва двухцветным растром Байера в цветах профиля, затем клетка за клеткой
// становится настоящей (k 0…1). Сборка — как у dots.frag (just shaders-picker).
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float cell;
    float k;
    vec4 bg;
    vec4 ink;
};
layout(binding = 1) uniform sampler2D src;

float bayer2(vec2 a) { a = floor(a); return fract(a.x / 2.0 + a.y * a.y * 0.75); }
float bayer4(vec2 a) { return bayer2(0.5 * a) * 0.25 + bayer2(a); }
float bayer8(vec2 a) { return bayer4(0.5 * a) * 0.25 + bayer2(a); }

void main() {
    vec2 c = floor(qt_TexCoord0 * size / cell);
    float b = bayer8(c) + 1.0 / 128.0;
    vec3 mid = texture(src, (c + 0.5) * cell / size).rgb;
    float lum = pow(dot(mid, vec3(0.299, 0.587, 0.114)), 0.75);
    vec3 dith = mix(bg.rgb, ink.rgb, step(b, lum));
    // проявляется слева направо широким фронтом, внутри фронта — по порогу клетки
    float t = clamp(k * 1.6 - qt_TexCoord0.x * 0.6, 0.0, 1.0);
    vec3 col = t > b ? texture(src, qt_TexCoord0).rgb : dith;
    fragColor = vec4(col, 1.0) * qt_Opacity;
}
