#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:fog.glsl>
#include <minecraft:globals.glsl>
#include <minecraft:projection.glsl>
#include <minecraft:sample_lightmap.glsl>
#include <minecraft:terrainglobals.glsl>
#ifndef MULTIDRAW_TERRAIN
    #include <minecraft:chunksection.glsl>
#endif
#include <tmep:water.glsl>
#include <tmep:lighting.glsl>
#include <tmep:foliage.glsl>

layout(location = 0) in vec3 Position;
layout(location = 1) in vec4 Color;
layout(location = 2) in vec2 UV0;
layout(location = 3) in ivec2 UV2;
#ifdef MULTIDRAW_TERRAIN
layout(location = 4) in ivec3 ChunkPosition;
layout(location = 5) in float ChunkVisibility;
#endif

uniform sampler2D Sampler0;
#ifndef OIT_ALPHA_ONLY
uniform sampler2D Sampler2;
#endif

layout(location = 0) out vec4 v_Color;
layout(location = 1) out vec2 v_TexCoord;
layout(location = 2) out float sphericalVertexDistance;
layout(location = 3) out float cylindricalVertexDistance;
layout(location = 4) out vec3 v_RegionPos;
layout(location = 5) out vec3 v_ViewPos;
layout(location = 6) flat out vec4 v_TimeDay;
layout(location = 7) out vec2 v_Light;
layout(location = 8) flat out vec2 v_SpriteMin;
layout(location = 9) out float v_WaveWeight;
layout(location = 10) out float v_Lift;
layout(location = 11) out vec4 v_Vert;
layout(location = 12) flat out vec4 v_Sun;
layout(location = 13) flat out vec4 v_SunColor;
layout(location = 14) flat out vec4 v_Vis;
layout(location = 15) out float chunkVisibility;
layout(location = 16) out vec2 v_WaterVote;
layout(location = 17) flat out vec4 v_WaterOrigin;

void main() {
    vec3 pos = Position + vec3(ChunkPosition - CameraBlockPos) + CameraOffset;
    ivec3 regionSize = ivec3(128, 64, 128);
    vec3 regionPos = vec3(((ChunkPosition % regionSize) + regionSize) % regionSize) + Position;
    float time = GameTime * 1200.0;
    vec2 atlasSize = vec2(TextureSize);
    vec2 texel = 1.0 / atlasSize;

    // A corner touches up to four sprites. Each vertex votes for the water kinds it can see; only the kind
    // that every corner of the quad sees is the quad's own, so the interpolated vote is 1 for it alone.
    float waterKind = 0.0;
    vec2 waterProbe = UV0;
    vec2 waterVote = vec2(0.0);
    vec4 waterOrigin = vec4(0.0);
    for (int i = 0; i < 4; i++) {
        vec2 probe = UV0 + texel * 0.5 * vec2((i & 1) == 0 ? -1.0 : 1.0, (i & 2) == 0 ? -1.0 : 1.0);
        float kind = water_kind(textureLod(Sampler0, probe, 0.0).a);
        waterVote = max(waterVote, vec2(kind > 0.5 && kind < 1.5 ? 1.0 : 0.0, kind > 1.5 ? 1.0 : 0.0));
        if (kind > waterKind && WATER_VERTEX_WAVES == 1) {
            waterKind = kind;
            waterProbe = probe;
        }
    }
    // Sprites are padded in the atlas with copies of their own edge texels, so the half-texel probes cannot
    // tell which way the sprite extends from this corner. Probes well past the padding can.
#ifndef OIT_ALPHA_ONLY
    if (waterVote.x + waterVote.y > 0.5) {
        for (int i = 0; i < 4; i++) {
            vec2 side = vec2((i & 1) == 0 ? -1.0 : 1.0, (i & 2) == 0 ? -1.0 : 1.0);
            vec2 probe = UV0 + texel * 96.0 * side;
            if (any(lessThan(probe, vec2(0.0))) || any(greaterThan(probe, vec2(1.0)))) {
                continue;
            }
            float kind = water_kind(textureLod(Sampler0, probe, 0.0).a);
            vec2 origin = round(UV0 * atlasSize) - step(side, vec2(0.0)) * WATER_SPRITE_PIXELS_VERTEX;
            if (kind > 0.5 && kind < 1.5) {
                waterOrigin.xy = origin;
            } else if (kind > 1.5) {
                waterOrigin.zw = origin;
            }
        }
    }
#endif
    v_WaterVote = waterVote;
    v_WaterOrigin = waterOrigin;

    int foliageKind = 0;
    bool foliageTop = false;
// Plants are only ever drawn in the cutout pass. The see-through passes (water, glass, ice) also define
// ALPHA_CUTOUT, and without this they ran the whole plant search on every vertex that was not water, three times
// over, once for each stage of the transparency.
#if defined(ALPHA_CUTOUT) && !defined(OIT) && !defined(BENCH_FOLIAGE_IN_TRANSPARENCY) || defined(ALPHA_CUTOUT) && defined(BENCH_FOLIAGE_IN_TRANSPARENCY)
    if (FOLIAGE_SWAY_ENABLED != 0 && waterKind < 0.5 && foliage_in_reach(length(pos))) {
        vec2 corner = floor(UV0 * atlasSize / 16.0 + 0.5) * 16.0;
        // The vertex sits on a corner shared by four sprites and only one is its own. Quads usually list their
        // corners in a fixed order, so the vertex number says which to try first; the others are still tried
        // after it, so a quad listed differently only costs time.
#ifdef BENCH_FOLIAGE_NO_HINT
        int first = 0;
#else
        const int FIRST_BY_VERTEX[4] = int[](0, 2, 3, 1);
        int first = FIRST_BY_VERTEX[gl_VertexIndex & 3];
#endif
        for (int n = 0; n < 4 && foliageKind == 0; n++) {
            int i = n ^ first;
            vec2 origin = corner - vec2((i & 1) == 0 ? 0.0 : 16.0, (i & 2) == 0 ? 0.0 : 16.0);
            foliageKind = foliage_kind(Sampler0, ivec2(origin));
            foliageTop = UV0.y * atlasSize.y - origin.y < 8.0;
        }
    }
#endif

    float waveWeight = water_wave_weight(waterKind, regionPos.y);
    float lift = 0.0;
    if (waveWeight > 0.0) {
        lift = water_vertex_lift(regionPos, WATER_DEBUG == 5 ? 0.0 : time) * waveWeight;
        pos.y += lift;
        regionPos.y += lift;
    }
    v_Lift = lift;
    v_WaveWeight = waveWeight;

    float phase = -1.0;
    float day = 1.0;
#ifndef OIT_ALPHA_ONLY
    phase = sun_clock_phase(Sampler2);
#endif
    if (foliageKind > 0) {
        float windWeather = 1.0;
#ifndef OIT_ALPHA_ONLY
        if (phase >= 0.0) {
            windWeather = sun_clock_weather(Sampler2);
        }
#endif
        vec3 offset = foliage_offset(foliageKind, foliageTop, regionPos, time) * foliage_weather_scale(foliageKind, windWeather) * foliage_distance_fade(length(pos));
        pos += offset;
        regionPos += offset;
    }

    gl_Position = ProjMat * ModelViewMat * vec4(pos, 1.0);
    sphericalVertexDistance = fog_spherical_distance(pos);
    cylindricalVertexDistance = fog_cylindrical_distance(pos);

#ifndef OIT_ALPHA_ONLY
    v_Color = Color * sample_lightmap(Sampler2, UV2);
    vec3 daylight = texture(Sampler2, vec2(0.5 / 16.0, 15.5 / 16.0)).rgb;
    day = dot(daylight, vec3(0.2126, 0.7152, 0.0722));
    if (phase >= 0.0) {
        vec3 sun = sun_clock_direction(phase);
        float weather = sun_clock_weather(Sampler2);
        LightState state = light_state(phase, weather);
        v_Sun = vec4(state.sun, weather);
        v_SunColor = vec4(state.sunColor, state.exposure);
        v_Vis = vec4(state.sunVisibility, state.moonVisibility, state.twilight, state.rain);
        day = mix(0.15, 1.0, smoothstep(-0.05, 0.4, sun.y)) * mix(0.6, 1.0, weather);
    } else {
        v_Sun = vec4(0.0, 1.0, 0.0, -1.0);
        v_SunColor = vec4(0.0);
        v_Vis = vec4(0.0);
    }
#else
    v_Color = Color;
    v_Sun = vec4(0.0, 1.0, 0.0, -1.0);
    v_SunColor = vec4(0.0);
    v_Vis = vec4(0.0);
#endif
    v_Vert = Color;
    v_TexCoord = UV0;
    v_RegionPos = regionPos;
    v_ViewPos = pos;
    v_TimeDay = vec4(time, day, phase, 0.0);
    v_Light = (vec2(UV2) + 8.0) / 256.0;
    v_SpriteMin = floor(waterProbe * atlasSize / WATER_SPRITE_PIXELS_VERTEX) * WATER_SPRITE_PIXELS_VERTEX * texel;

    const float chunkFullyVisibleRange = 16.0;
    float dist = length(pos);
    chunkVisibility = mix(1.0, ChunkVisibility, clamp((dist - chunkFullyVisibleRange) / chunkFullyVisibleRange, 0.0, 1.0));
}
