#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:globals.glsl>
#include <tmep:precision.glsl>
#include <tmep:roll_marker.glsl>

uniform sampler2D InSampler;
uniform sampler2D PreviousSampler;

layout(location = 0) in vec2 texCoord;

layout(std140) uniform VenomEase {
    vec4 Ease;
};

layout(location = 0) out vec4 fragColor;

vec4 clock_encode(float time) {
    float scaled = floor(fract(time) * 16777215.0 + 0.5);
    float high = floor(scaled / 65536.0);
    float mid = floor((scaled - high * 65536.0) / 256.0);
    return vec4(high, mid, scaled - high * 65536.0 - mid * 256.0, 255.0) / 255.0;
}

float clock_decode(vec4 color) {
    vec3 bytes = floor(color.rgb * 255.0 + 0.5);
    return (bytes.r * 65536.0 + bytes.g * 256.0 + bytes.b) / 16777215.0;
}

void main() {
    if (int(gl_FragCoord.x) == 1) {
        fragColor = clock_encode(GameTime);
        return;
    }
    vec4 clockTexel = texelFetch(PreviousSampler, ivec2(1, 0), 0);
    float seconds = 0.0;
    if (clockTexel.a > 0.5) {
        float now = clock_decode(clock_encode(GameTime));
        seconds = min(fract(now - clock_decode(clockTexel) + 1.0) * 1200.0, 0.25);
    }
    vec4 previousTexel = texelFetch(PreviousSampler, ivec2(0, 0), 0);
    float previous = previousTexel.a > 0.5 ? precise_decode(previousTexel) : 0.0;
    float sent;
    float target = venom_decode(texelFetch(InSampler, venom_pixel(textureSize(InSampler, 0)), 0).rgb, sent) ? sent : 1.0;
    float stride = seconds / max(target > previous ? Ease.x : Ease.y, 0.001);
    fragColor = precise_encode(previous + clamp(target - previous, -stride, stride));
}
