#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:fog.glsl>
#include <minecraft:dynamictransforms.glsl>
#include <minecraft:projection.glsl>

layout(location = 0) in vec3 Position;

layout(location = 0) out float sphericalVertexDistance;
layout(location = 1) out float cylindricalVertexDistance;
layout(location = 2) out vec3 skyPosition;
layout(location = 3) flat out float skyTop;

void main() {
    vec3 position = Position;
    float rim = length(Position.xz);
    skyTop = Position.y > 0.0 ? 1.0 : 0.0;
    if (Position.y > 0.0 && rim > 1.0) {
        position = normalize(vec3(Position.x * 0.05, -rim, Position.z * 0.05)) * length(Position);
    }
    gl_Position = ProjMat * ModelViewMat * vec4(position, 1.0);
    skyPosition = position;

    sphericalVertexDistance = fog_spherical_distance(Position);
    cylindricalVertexDistance = fog_cylindrical_distance(Position);
}
