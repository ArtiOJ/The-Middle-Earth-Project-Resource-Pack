#ifndef TMEP_FOLIAGE_GLSL
#define TMEP_FOLIAGE_GLSL

#include <tmep:settings.glsl>

// FOLIAGE_SWAY_ENABLED: 0 no sway, 1 real wind, 2 faked wind. Faked wind accepts a sprite as foliage on two
// matching texels instead of three and moves it with two sine waves instead of a dozen.
#if FOLIAGE_SWAY_ENABLED == 2
const int FOLIAGE_VOTES = 2;
const float FOLIAGE_SWAY_DISTANCE = 40.0;
#else
const int FOLIAGE_VOTES = 3;
const float FOLIAGE_SWAY_DISTANCE = 64.0;
#endif

// Sway moves a plant by a few hundredths of a block, which is less than a pixel once it is some way off. Past
// FOLIAGE_SWAY_DISTANCE blocks nothing sways and, more to the point, nothing is even checked for being a plant;
// the movement eases out before that so there is no line where it stops.
bool foliage_in_reach(float distance) {
#ifdef BENCH_FOLIAGE_NO_DISTANCE
    return true;
#else
    return distance < FOLIAGE_SWAY_DISTANCE;
#endif
}

float foliage_distance_fade(float distance) {
#ifdef BENCH_FOLIAGE_NO_DISTANCE
    return 1.0;
#else
    return 1.0 - smoothstep(FOLIAGE_SWAY_DISTANCE * 0.6, FOLIAGE_SWAY_DISTANCE, distance);
#endif
}

const int FOLIAGE_LEAVES = 1;
const int FOLIAGE_PLANT = 2;
const int FOLIAGE_DOUBLE_LOWER = 3;
const int FOLIAGE_DOUBLE_UPPER = 4;
const int FOLIAGE_VINE = 5;
const int FOLIAGE_GRASS = 6;
const int FOLIAGE_HANGING = 7;

const float FOLIAGE_STRENGTH = 1.0;
const float FOLIAGE_SPEED = 1.0;
const float FOLIAGE_RAIN_BOOST = 1.5;
const float FOLIAGE_HANGING_STRENGTH = 0.35;
const float FOLIAGE_HANGING_SPEED = 0.5;

int foliage_code(sampler2D atlas, ivec2 texel) {
    vec4 color = texelFetch(atlas, texel, 0);
    // The game overwrites the colour of see-through texels, faint ones included, so they carry no marker. They
    // must be skipped before decoding: the fill colour decodes as a valid marker of the wrong kind now and then,
    // and that would make the shader throw out a real plant.
    if (color.a < 0.5) {
        return -2;
    }
    uvec3 bits = uvec3(color.rgb * 255.0 + 0.5) & uvec3(7u);
    uint x = uint(texel.x & 15);
    uint y = uint(texel.y & 15);
    uint raw = bits.r | (bits.g << 3u) | (bits.b << 6u);
    uint code = raw ^ ((x * 37u + y * 101u + x * y * 29u + 173u) & 511u);
    if ((code >> 3u) == 45u) {
        return int(code & 7u);
    }
    // texels that carry a glow marker instead (glow berries) say nothing about foliage either way
    uint glow = raw ^ ((x * 37u + y * 101u + x * y * 29u) & 511u);
    return glow >= 342u && glow <= 344u ? -2 : -1;
}

// Written by tools/mark_foliage.py --probes. Every marked texture has a solid texel among the first
// FOLIAGE_PROBE_COVER positions, and three among all of them. So a sprite that shows nothing solid in the cover
// positions is not foliage and is dropped there, without reading the rest.
const int FOLIAGE_PROBE_COVER = 4;
const int FOLIAGE_PROBE_COUNT = 10;
const ivec2 FOLIAGE_PROBES[10] = ivec2[](ivec2(7, 15), ivec2(8, 6), ivec2(6, 13), ivec2(3, 1), ivec2(7, 13), ivec2(4, 15), ivec2(8, 14), ivec2(4, 9), ivec2(12, 1), ivec2(11, 5));

int foliage_kind(sampler2D atlas, ivec2 origin) {
    int kind = -1;
    int votes = 0;
    for (int i = 0; i < FOLIAGE_PROBE_COUNT; i++) {
        int code = foliage_code(atlas, origin + FOLIAGE_PROBES[i]);
        if (code == -2) {
#ifndef BENCH_FOLIAGE_FULL_SCAN
            if (i + 1 == FOLIAGE_PROBE_COVER && votes == 0) {
                return 0;
            }
#endif
            continue;
        }
        if (code == -1 || (kind > 0 && code != kind)) {
            return 0;
        }
        kind = code;
        votes++;
        if (votes >= FOLIAGE_VOTES) {
            return kind;
        }
    }
    return votes >= 1 ? kind : 0;
}

vec3 foliage_wave(vec3 pos, float cycle, float fm, float f0, float f1, float f2, float f3, float f4, float f5) {
    const float HALF = 6.2831853 * 10.0 / 128.0;
    const float FULL = 6.2831853 * 20.0 / 128.0;
    const float HALF_Y = 6.2831853 * 5.0 / 64.0;
    const float FULL_Y = 6.2831853 * 10.0 / 64.0;
    float magnitude = sin(cycle * fm + pos.x * HALF + pos.z * HALF + pos.y * HALF_Y) * 0.014 + 0.034;
    float d0 = sin(cycle * f0);
    float d1 = sin(cycle * f1);
    float d2 = sin(cycle * f2);
    vec3 wave;
    wave.x = sin(cycle * f3 + d0 + d1 - pos.x * FULL + pos.z * FULL + pos.y * FULL_Y) * magnitude;
    wave.z = sin(cycle * f4 + d1 + d2 + pos.x * FULL - pos.z * FULL + pos.y * FULL_Y) * magnitude;
    wave.y = sin(cycle * f5 + d2 + d0 + pos.z * FULL) * magnitude;
    return wave;
}

vec3 foliage_move(vec3 pos, float cycle, float f0, float f1, float f2, float f3, float f4, float f5, vec3 amp1, vec3 amp2) {
    vec3 first = foliage_wave(pos, cycle, 0.0027, 0.0127, 0.0089, 0.0114, 0.0063, 0.0224, 0.0015) * amp1;
    vec3 second = foliage_wave(pos + first, cycle, 0.0348, f0, f1, f2, f3, f4, f5) * amp2;
    return first + second;
}

#if FOLIAGE_SWAY_ENABLED == 2
vec3 foliage_offset(int kind, bool top, vec3 pos, float seconds) {
    bool whole = kind == FOLIAGE_LEAVES || kind == FOLIAGE_VINE || kind == FOLIAGE_HANGING || kind == FOLIAGE_DOUBLE_UPPER;
    if (!whole && !top) {
        return vec3(0.0);
    }
    float t = seconds * FOLIAGE_SPEED;
    vec2 wave = vec2(sin(t * 1.9 + pos.x * 0.9 + pos.z * 0.6 + pos.y * 0.4), sin(t * 1.4 + pos.z * 0.8 - pos.x * 0.5 + 1.7));
    // sizes chosen to match what the real wind gives each kind on average
    float reach = kind == FOLIAGE_GRASS ? 0.09 : (kind == FOLIAGE_LEAVES ? 0.035 : (kind == FOLIAGE_HANGING ? 0.012 : (kind == FOLIAGE_VINE ? 0.02 : 0.03)));
    return vec3(wave.x, 0.0, wave.y) * reach * FOLIAGE_STRENGTH;
}
#else
vec3 foliage_offset(int kind, bool top, vec3 pos, float seconds) {
    float cycle = 150.796447 * seconds * FOLIAGE_SPEED;
    vec3 offset = vec3(0.0);
    if (kind == FOLIAGE_LEAVES) {
        offset = foliage_move(pos, cycle, 0.0040, 0.0064, 0.0043, 0.0035, 0.0037, 0.0041, vec3(1.0, 0.2, 1.0), vec3(0.5, 0.1, 0.5));
    } else if (kind == FOLIAGE_HANGING) {
        // cave plants hang in still air: a slow, small, purely sideways drift
        offset = foliage_move(pos, cycle * FOLIAGE_HANGING_SPEED, 0.0040, 0.0064, 0.0043, 0.0035, 0.0037, 0.0041, vec3(1.0, 0.0, 1.0), vec3(0.4, 0.0, 0.4)) * FOLIAGE_HANGING_STRENGTH;
    } else if (kind == FOLIAGE_VINE) {
        offset = foliage_move(pos, cycle, 0.0040, 0.0064, 0.0043, 0.0035, 0.0037, 0.0041, vec3(0.5, 1.0, 0.5), vec3(0.25, 0.5, 0.25));
    } else if (kind == FOLIAGE_GRASS && top) {
        offset = foliage_move(pos, cycle, 0.0041, 0.0070, 0.0044, 0.0038, 0.0063, 0.0, vec3(2.6, 1.4, 2.6), vec3(0.0));
    } else if ((kind == FOLIAGE_PLANT && top) || (kind == FOLIAGE_DOUBLE_LOWER && top) || kind == FOLIAGE_DOUBLE_UPPER) {
        offset = foliage_move(pos, cycle, 0.0041, 0.0070, 0.0044, 0.0038, 0.0240, 0.0, vec3(0.8, 0.0, 0.8), vec3(0.4, 0.0, 0.4));
    }
    return offset * FOLIAGE_STRENGTH;
}
#endif

// How much the weather strengthens the sway; windWeather is 1 in clear weather and falls in rain.
float foliage_weather_scale(int kind, float windWeather) {
    return kind == FOLIAGE_HANGING ? 1.0 : mix(FOLIAGE_RAIN_BOOST, 1.0, smoothstep(0.69, 1.0, windWeather));
}

#endif
