#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:fog.glsl>
#include <minecraft:dynamictransforms.glsl>
#include <minecraft:oit.glsl>
#include <tmep:water_depth.glsl>

uniform sampler2D Sampler0;

layout(location = 0) in float sphericalVertexDistance;
layout(location = 1) in float cylindricalVertexDistance;
layout(location = 2) in vec2 texCoord0;
layout(location = 3) in vec4 vertexColor;

#ifndef OIT_ALPHA_ONLY
layout(location = 0) out vec4 fragColor;
#endif

const ivec3 RAIN_MARKER = ivec3(211, 221, 237);

vec4 calculateFinalColor(vec4 color) {
    #ifdef OIT_ACCUMULATE
    color = sampleColorForAccumulation(color);
    vec4 fogColor = vec4(FogColor.rgb * color.a, FogColor.a);
    #else
    vec4 fogColor = FogColor;
    #endif
    return apply_fog(color, sphericalVertexDistance, cylindricalVertexDistance, FogEnvironmentalStart, FogEnvironmentalEnd, FogRenderDistanceStart, FogRenderDistanceEnd, fogColor);
}

void main() {
    vec4 texel = texture(Sampler0, texCoord0);
    vec4 color = texel * vertexColor * ColorModulator;
    float cutoff = 0.1;
    bool rain = texel.a > 0.0 && all(equal(ivec3(round(texel.rgb * 255.0)), RAIN_MARKER));
    if (rain) {
        float light = max(max(vertexColor.r, vertexColor.g), vertexColor.b);
        // the nearest rain is drawn after the shader's own sky and lighting, straight over the finished picture: a
        // tint taken from the vanilla fog came out darker than the sky high up and lighter near the horizon. A pale
        // streak at low opacity reads as rain over any sky (dimmer by night, with the light)
        color.rgb = vec3(0.86, 0.89, 0.95) * mix(0.22, 1.0, light);
        color.a = texel.a * vertexColor.a * 0.32 * smoothstep(1.2, 4.0, sphericalVertexDistance) * (1.0 - smoothstep(5.0, 12.0, sphericalVertexDistance) * 0.45);
        cutoff = 0.02;
    }
    if (color.a < cutoff) {
        discard;
    }
    #if defined(OIT_DEPTH_BOUNDS) && defined(TMEP_OIT_FLAGS)
    oitDepthBoundsRain = rain;
    #endif
    #if !defined(OIT_ALPHA_ONLY) && !defined(OIT_ACCUMULATE) && !defined(OIT_DEPTH_BOUNDS) && !defined(OIT_TRANSMITTANCE)
    // without improved transparency, rain writes its own depth: mark it, so the sky pass knows these pixels are drops
    // in front of the sky and not something solid (with improved transparency, oit_composite marks it instead)
    gl_FragDepth = rain ? water_depth_mark_flag(gl_FragCoord.z, 0.125) : gl_FragCoord.z;
    #endif
    #ifdef OIT_ALPHA_ONLY
    executeAlphaOnlyPhase(gl_FragCoord.z, color.a);
    #else
    fragColor = calculateFinalColor(color);
    #endif
}
