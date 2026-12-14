#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:light.glsl>
#include <minecraft:fog.glsl>
#include <minecraft:dynamictransforms.glsl>
#include <minecraft:projection.glsl>
#include <minecraft:sample_lightmap.glsl>
#include <tmep:roll_marker.glsl>

layout(location = 0) in vec3 Position;
layout(location = 1) in vec4 Color;
layout(location = 2) in vec2 UV0;
layout(location = 3) in ivec2 UV1;
layout(location = 4) in ivec2 UV2;
#ifdef GLINT_SPECIAL
layout(location = 5) in vec2 UV3;
#endif
layout(location = 6) in vec3 Normal;

uniform sampler2D Sampler0;

#ifndef OIT_ALPHA_ONLY
uniform sampler2D Sampler1;
uniform sampler2D Sampler2;

layout(location = 0) out float sphericalVertexDistance;
layout(location = 1) out float cylindricalVertexDistance;
#endif
layout(location = 2) out vec4 vertexColor;
#ifndef OIT_ALPHA_ONLY
layout(location = 3) out vec4 lightMapColor;
layout(location = 4) out vec4 overlayColor;
#endif

layout(location = 5) out vec2 texCoord0;
#ifdef GLINT
layout(location = 6) out vec2 texCoordGlint;
#endif
layout(location = 7) flat out float rollMarker;
layout(location = 8) flat out float rollDegrees;

void main() {
    gl_Position = ProjMat * ModelViewMat * vec4(Position, 1.0);

    rollMarker = 0.0;
    rollDegrees = 0.0;
    bool rollTint = roll_marker_tint(Color);
    bool zoomTint = roll_zoom_tint(Color);
    bool easeTint = roll_ease_tint(Color);
    bool venomRow = venom_tint(Color);
    if (rollTint || zoomTint || easeTint || venomRow) {
        vec2 texel = 0.5 / vec2(textureSize(Sampler0, 0));
        bool sprite = false;
        for (int i = 0; i < 4; i++) {
            vec2 probe = UV0 + texel * vec2((i & 1) == 0 ? -1.0 : 1.0, (i & 2) == 0 ? -1.0 : 1.0);
            sprite = sprite || all(equal(round(textureLod(Sampler0, probe, 0.0).rgb * 255.0), ROLL_SPRITE_SIGNATURE));
        }
        if (sprite) {
            const vec2 corners[4] = vec2[](vec2(0.0, 0.0), vec2(1.0, 0.0), vec2(1.0, 1.0), vec2(0.0, 1.0));
            float raw = roll_marker_raw(Color);
            gl_Position = raw > 0.5 ? roll_marker_position(corners[gl_VertexIndex % 4], venomRow ? 3.0 : easeTint ? 2.0 : zoomTint ? 1.0 : 0.0) : vec4(0.0, 0.0, 2.0, 1.0);
            rollMarker = venomRow ? 4.0 : easeTint ? 3.0 : zoomTint ? 2.0 : 1.0;
            rollDegrees = venomRow ? venom_value(raw) : easeTint ? roll_ease_value(raw) : zoomTint ? roll_zoom_value(raw) : roll_marker_degrees(raw);
        }
    }

    #ifndef OIT_ALPHA_ONLY
    sphericalVertexDistance = fog_spherical_distance(Position);
    cylindricalVertexDistance = fog_cylindrical_distance(Position);
    #endif
    vertexColor = minecraft_mix_light(Light0_Direction, Light1_Direction, Normal, Color);
    #ifndef OIT_ALPHA_ONLY
    lightMapColor = sample_lightmap(Sampler2, UV2);
    overlayColor = texelFetch(Sampler1, UV1, 0);
    #endif

    texCoord0 = UV0;
    #ifdef GLINT
    #ifdef GLINT_SPECIAL
    texCoordGlint = (TextureMat * vec4(UV3, 0.0, 1.0)).xy;
    #else
    texCoordGlint = (TextureMat * vec4(UV0, 0.0, 1.0)).xy;
    #endif
    #endif
}
