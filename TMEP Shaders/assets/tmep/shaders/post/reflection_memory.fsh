#version 330
#extension GL_ARB_separate_shader_objects : require

#define CAMERA_FROM_QUAD

#include <tmep:water_post.glsl>
#include <tmep:reflection_memory.glsl>

uniform sampler2D InSampler;
uniform sampler2D DepthSampler;
uniform sampler2D ReflectionSampler;
uniform sampler2D MemorySampler;

layout(location = 0) in vec2 texCoord;
layout(location = 20) flat in vec4 previousCamera[5];

layout(location = 0) out vec4 fragColor;

// Keeps, for every bit of water, the colour of the last reflection it found and when. Water that found one this
// frame stores it fresh; water that did not carries its old one along with the camera until it is too old.
void main() {
    fragColor = vec4(0.0);
#ifdef BENCH_NO_REFLECTION_MEMORY
    return;
#endif
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    if (!water_post_is_water_pixel(DepthSampler, pixel)) {
        return;
    }
    vec4 current = texelFetch(ReflectionSampler, pixel, 0);
    float weight = reflection_weight(current.a);
    if (reflection_found(current.a) && weight > 0.02) {
        fragColor = vec4(clamp(current.rgb / weight, 0.0, 1.0), reflection_memory_stamp());
        return;
    }
    Camera camera = camera_load(InSampler);
    if (!camera.valid || previousCamera[4].w < 0.5) {
        return;
    }
    float depth = water_post_scene_depth(DepthSampler, pixel);
    vec3 origin = camera_relative(camera, texCoord, depth);
    mat4 previousViewProjection = mat4(previousCamera[0], previousCamera[1], previousCamera[2], previousCamera[3]);
    vec4 clip = previousViewProjection * vec4(origin + previousCamera[4].xyz, 1.0);
    if (clip.w <= 1e-4) {
        return;
    }
    vec2 previousUv = clip.xy / clip.w * 0.5 + 0.5;
    if (any(lessThanEqual(previousUv, vec2(0.0))) || any(greaterThanEqual(previousUv, vec2(1.0)))) {
        return;
    }
    ivec2 size = textureSize(MemorySampler, 0);
    ivec2 texel = ivec2(previousUv * vec2(size));
    // Only this water's own entry is carried. Borrowing a neighbour's here would copy its fresh timestamp too,
    // and water that has run out of memory would be refilled from its edges, fade, and refill, over and over.
    vec4 stored = texelFetch(MemorySampler, texel, 0);
    float age = reflection_memory_age(stored.a);
    if (age >= 0.0 && age < REFLECTION_MEMORY_HOLD + REFLECTION_MEMORY_FADE) {
        float blocks = length(previousCamera[4].xyz);
        float stamp = reflection_memory_travel(stored.a, blocks, gl_FragCoord.xy);
        if (reflection_memory_age(stamp) < REFLECTION_MEMORY_HOLD + REFLECTION_MEMORY_FADE) {
            fragColor = vec4(stored.rgb, stamp);
        }
    }
}
