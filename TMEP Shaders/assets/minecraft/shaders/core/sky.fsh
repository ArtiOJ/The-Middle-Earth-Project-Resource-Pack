#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:fog.glsl>
#include <minecraft:dynamictransforms.glsl>

layout(location = 0) in float sphericalVertexDistance;
layout(location = 1) in float cylindricalVertexDistance;
layout(location = 2) in vec3 skyPosition;
layout(location = 3) flat in float skyTop;

layout(location = 0) out vec4 fragColor;

void main() {
    float spherical = sphericalVertexDistance;
    float cylindrical = cylindricalVertexDistance;
    if (skyTop > 0.5) {
        vec3 direction = normalize(skyPosition);
        float reach = direction.y > 1e-4 ? min(16.0 * length(direction.xz) / direction.y / 512.0, 1.0) : 1.0;
        spherical = mix(16.0, length(vec2(512.0, 16.0)), reach);
        cylindrical = mix(16.0, 512.0, reach);
    }
    vec3 color = apply_fog(ColorModulator, spherical, cylindrical, 0.0, FogSkyEnd, FogSkyEnd, FogSkyEnd, FogColor).rgb;
    uvec3 bytes = uvec3(clamp(color, 0.0, 1.0) * 255.0 + 0.5);
    fragColor = vec4(vec3((bytes & uvec3(248u)) | uvec3(5u, 2u, 6u)) / 255.0, 0.0);
}
