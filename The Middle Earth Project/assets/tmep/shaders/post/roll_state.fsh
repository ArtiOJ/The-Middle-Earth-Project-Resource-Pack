#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:globals.glsl>
#include <tmep:precision.glsl>
#include <tmep:roll_marker.glsl>

uniform sampler2D InSampler;
uniform sampler2D PreviousSampler;

layout(location = 0) in vec2 texCoord;

layout(std140) uniform RollEase {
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
    float previous = previousTexel.a > 0.5 ? fract(precise_decode(previousTexel)) : 0.0;
    ivec2 size = textureSize(InSampler, 0);
    float sentDegrees;
    bool sent = roll_marker_decode(texelFetch(InSampler, roll_marker_pixel(size), 0).rgb, sentDegrees);
    float target = sent ? fract(sentDegrees / 360.0) : 0.0;
    float gap = fract(target - previous + 0.5) - 0.5;
    float sentEase;
    float ease = roll_ease_decode(texelFetch(InSampler, roll_ease_pixel(size), 0).rgb, sentEase) ? sentEase : Ease.x;
    float share = 1.0 - pow(1.0 - clamp(ease, 0.0, 1.0), seconds * 60.0);
    float value = fract(previous + gap * share);
    if (abs(gap * (1.0 - share)) < 0.0002) {
        value = target;
    }
    if (int(gl_FragCoord.x) == 0) {
        fragColor = precise_encode(value);
        return;
    }
    float sentZoom;
    bool zoomSent = roll_zoom_decode(texelFetch(InSampler, roll_zoom_pixel(size), 0).rgb, sentZoom);
    if (!zoomSent && sent) {
        fragColor = precise_encode(0.0);
        return;
    }
    vec4 zoomTexel = texelFetch(PreviousSampler, ivec2(2, 0), 0);
    float storedZoom = zoomTexel.a > 0.5 ? precise_decode(zoomTexel) * ROLL_ZOOM_RANGE : 0.0;
    float previousZoom = storedZoom > 0.5 ? storedZoom : roll_cover(roll_wrap_degrees(previous * 360.0), float(size.x) / float(size.y));
    float targetZoom = zoomSent ? sentZoom : 1.0;
    float zoom = previousZoom + (targetZoom - previousZoom) * share;
    if (abs(targetZoom - zoom) < 0.0005) {
        zoom = targetZoom;
    }
    fragColor = precise_encode(zoom / ROLL_ZOOM_RANGE);
}
