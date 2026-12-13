#include <tmep:settings.glsl>
#include <tmep:mist.glsl>

const int FOG_SHAPE_SPHERICAL = 0;
const int FOG_SHAPE_CYLINDRICAL = 1;

float linear_fog_value(float vertexDistance, float fogStart, float fogEnd) {
    if (vertexDistance <= fogStart) {
        return 0.0;
    } else if (vertexDistance >= fogEnd) {
        return 1.0;
    }

    return (vertexDistance - fogStart) / (fogEnd - fogStart);
}

float total_fog_value(float sphericalVertexDistance, float cylindricalVertexDistance, float environmentalStart, float environmantalEnd, float renderDistanceStart, float renderDistanceEnd) {
    return max(linear_fog_value(sphericalVertexDistance, environmentalStart, environmantalEnd), linear_fog_value(cylindricalVertexDistance, renderDistanceStart, renderDistanceEnd));
}

vec4 _linearFog(vec4 fragColor, vec2 fragDistance, vec4 fogColor, vec2 environmentFog, vec2 renderFog, float fadeFactor) {
#ifdef BENCH_NO_MIST
    return vec4(mix(fragColor.rgb, fogColor.rgb, max(1.0 - fadeFactor, total_fog_value(fragDistance.y, fragDistance.x, environmentFog.x, environmentFog.y, renderFog.x, renderFog.y)) * fogColor.a), fragColor.a);
#endif
    float weight = mist_zone_weight(u_FogColor.rgb);
    float environmental = mix(linear_fog_value(fragDistance.y, environmentFog.x, environmentFog.y), mist_fog_value(fragDistance.y, environmentFog.y), weight);
    float fogValue = max(1.0 - fadeFactor, max(environmental, linear_fog_value(fragDistance.x, renderFog.x, renderFog.y)));
    vec3 mistColor = fogColor.rgb * mist_glow_factor(u_FogColor.rgb, weight);
    return vec4(mix(fragColor.rgb, mistColor, fogValue * fogColor.a), fragColor.a);
}

vec2 getFragDistance(vec3 position) {
#ifdef USE_SPHERICAL_FOG
    return vec2(length(position), length(position));
#else
    return vec2(max(length(position.xz), abs(position.y)), length(position));
#endif
}