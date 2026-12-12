#version 330
#extension GL_ARB_separate_shader_objects : require

#define CAMERA_FROM_QUAD

// The region pass, right after haze on every level that has haze: see include/region_pass.glsl. It also lays the
// mist zones (post/mist.fsh, drawn smaller) over the scene first, so a region's fog veils a far bank like the land.

#include <tmep:region_pass.glsl>

uniform sampler2D SceneSampler;
uniform sampler2D InSampler;
uniform sampler2D CameraSampler;
uniform sampler2D DepthSampler;
uniform sampler2D ParamsSampler;
uniform sampler2D MistSampler;

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

float mistViewDepth(Camera camera, ivec2 pixel, ivec2 screen) {
    float depth = texelFetch(DepthSampler, pixel, 0).r;
    if (depth <= 0.0) {
        return 1e5;
    }
    vec2 ndc = (vec2(pixel) + 0.5) / vec2(screen) * 2.0 - 1.0;
    vec4 row = vec4(camera.inverseProjection[0][3], camera.inverseProjection[1][3], camera.inverseProjection[2][3], camera.inverseProjection[3][3]);
    return 1.0 / max(dot(row, vec4(ndc, camera_clip_depth(depth), 1.0)), 1e-6);
}

// The mist was marched for one full-size pixel in each of its own; of the four around this pixel, the ones whose
// pixel lies at about this pixel's depth count, so the mist stays behind a near leaf instead of bleeding over it.
vec3 applyMist(Camera camera, ivec2 pixel, vec3 color) {
    ivec2 low = textureSize(MistSampler, 0);
    ivec2 screen = textureSize(DepthSampler, 0);
    vec2 position = texCoord * vec2(low) - 0.5;
    ivec2 base = ivec2(floor(position));
    vec2 f = position - vec2(base);
    float here = mistViewDepth(camera, pixel, screen);
    vec4 total = vec4(0.0);
    float weights = 0.0;
    vec4 closest = vec4(0.0);
    float closestGap = 1e9;
    for (int i = 0; i < 4; i++) {
        ivec2 corner = ivec2(i & 1, i >> 1);
        ivec2 cell = clamp(base + corner, ivec2(0), low - 1);
        vec4 mist = texelFetch(MistSampler, cell, 0);
        ivec2 marched = clamp(ivec2((vec2(cell) + 0.5) / vec2(low) * vec2(screen)), ivec2(0), screen - 1);
        float gap = abs(mistViewDepth(camera, marched, screen) - here) / max(here, 1.0);
        vec2 along = mix(1.0 - f, f, vec2(corner));
        float weight = along.x * along.y * exp(-gap * gap * 400.0);
        total += mist * weight;
        weights += weight;
        if (gap < closestGap) {
            closestGap = gap;
            closest = mist;
        }
    }
    vec4 mist = weights > 1e-4 ? total / weights : closest;
    return color * (1.0 - mist.a) + mist.rgb;
}

void main() {
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    vec4 raw = texelFetch(InSampler, pixel, 0);
    fragColor = raw;
    bool mist = params_get(ParamsSampler, SMOOTH_MIST_0) > 0.001 || params_get(ParamsSampler, SMOOTH_MIST_1) > 0.001;
    bool region = params_get(ParamsSampler, SMOOTH_FOG_DENSITY) > 0.001 || params_get(ParamsSampler, SMOOTH_VENOM) > 0.001 || region_active(region_look(ParamsSampler));
    if (!mist && !region) {
        return;
    }
    Camera camera = camera_load(CameraSampler);
    if (!camera.valid || camera_is_data_pixel(pixel)) {
        return;
    }
    vec3 color = raw.rgb;
    if (mist) {
        color = applyMist(camera, pixel, color);
    }
    if (region && camera.skyValid && !camera.underwater) {
        color = region_pass(camera, pixel, texCoord, color, DepthSampler, SceneSampler, CameraSampler, ParamsSampler);
    }
    fragColor = vec4(color, raw.a);
}
