#ifndef TMEP_MIST_ZONES_GLSL
#define TMEP_MIST_ZONES_GLSL

// Mist zones: banks of mist the server places in the world (the datapack's tmep:mist/zone/* functions, or the
// Ringcraft plugin writing the same values). The two zones nearest the player ride in the camera strip, after the
// region params; post/mist.fsh marches through them (High, Medium) or post/regions.fsh integrates them in one go
// (Performance), and the result sits in the world: you see a bank from outside, walk into it and out of it.
//
// A zone is a round, flat-floored bank: it lies on its floor level, thickest there and thinning upward, its top
// heaped into billows and its rim ragged. Terrain stops the view as usual, so hills rise out of it and valleys
// fill with it. Wire layout, per zone, six 16-bit values (param PARAM_MIST_ZONE + zone * MIST_ZONE_SLOTS + k):
//   0  centre X + 32768 (whole blocks)
//   1  centre Z + 32768
//   2  (floor Y + 2048) * 8 (eighths of a block)
//   3  radius / 2 (high byte, so up to 510 blocks) | thickness * 4 (low byte, so up to 63.75 blocks)
//   4  colour, RGB565: the mist's hue (its brightness comes from the light, and from glow)
//   5  density (high byte, 1 to 255; 0 means no zone) | glow (low byte, 0 to 255: light of its own, for eerie mist)
// The sender only needs to send zones whose rim is within MIST_ZONE_RANGE of the player; nearer than that they
// fade in here by distance, so a zone that comes or goes at the edge of the range never pops.

#include <tmep:world.glsl>
#include <tmep:shader_params.glsl>
#include <tmep:atmosphere.glsl>

const float MIST_ZONE_RANGE = 256.0;
// extinction per block at density 1, where the mist is thickest
const float MIST_EXTINCTION = 0.16;
// world blocks per noise texel for the billows and for the fraying detail (a whole fraction of the billows, so
// everything below that moves by whole billow periods also moves by whole detail periods)
const float MIST_BILLOW_BLOCKS = 2.6;
const float MIST_DETAIL_BLOCKS = MIST_BILLOW_BLOCKS / 4.0;
// How the mist moves, in noise periods per 20 minutes (the game clock wraps then, so every motion must come back to
// where it started): a slow drift along the zone's own heading (5 periods: about 0.35 blocks a second), the billows
// rising through themselves (2: about 0.14), and the fraying detail churning faster (3 detail periods more).
const float MIST_DRIFT_PERIODS = 5.0;
const float MIST_CHURN_PERIODS = 2.0;
const float MIST_FRAY_PERIODS = 3.0;
// headings whose steps are whole periods on both axes (3-4-5 triangles), so the drift wraps cleanly
const vec2 MIST_HEADINGS[8] = vec2[](vec2(5.0, 0.0), vec2(4.0, 3.0), vec2(0.0, 5.0), vec2(-3.0, 4.0),
                                     vec2(-5.0, 0.0), vec2(-4.0, -3.0), vec2(0.0, -5.0), vec2(3.0, -4.0));
// light: sunlight scattered forward toward the eye, the open sky's light, a floor so it still reads at night, glow
const float MIST_FORWARD = 1.6;
const float MIST_AMBIENT = 0.9;
const float MIST_NIGHT_FLOOR = 0.012;
const float MIST_GLOW = 0.55;
const vec2 MIST_NOISE_ATLAS = vec2(272.0, 136.0);

struct MistZone {
    vec3 center;      // world x, floor y, z
    float radius;
    float thickness;
    vec3 albedo;      // linear, its brightest channel 0.9
    float density;    // 0 to 1
    float glow;       // 0 to 1
    float strength;   // 0 to 1: sent and faded in, and near enough
    vec3 drift;       // where the billows have drifted and risen to (world blocks)
    vec3 fray;        // and the fraying detail, on top of that
};

uint mist_raw(sampler2D scene, int slot) {
    return uint(round(camera_slot(scene, CAMERA_DATA_PARAM_SLOT + slot) * 65535.0));
}

/** Zone `zone` (0 or 1) as sent, read from the camera strip of `scene`, with its smoothed strength from `params`. */
MistZone mist_zone(sampler2D scene, sampler2D params, int zone, vec3 cameraOrigin, float seconds) {
    int base = PARAM_MIST_ZONE + zone * MIST_ZONE_SLOTS;
    MistZone z;
    uint size = mist_raw(scene, base + 3);
    uint color = mist_raw(scene, base + 4);
    uint look = mist_raw(scene, base + 5);
    z.center = vec3(float(mist_raw(scene, base)) - 32768.0, float(mist_raw(scene, base + 2)) / 8.0 - 2048.0, float(mist_raw(scene, base + 1)) - 32768.0);
    z.radius = float(size >> 8u) * 2.0;
    z.thickness = float(size & 255u) * 0.25;
    vec3 hue = light_to_linear(vec3(float((color >> 11u) & 31u) / 31.0, float((color >> 5u) & 63u) / 63.0, float(color & 31u) / 31.0));
    z.albedo = hue / max(max(max(hue.r, hue.g), hue.b), 0.02) * 0.9;
    z.density = float(look >> 8u) / 255.0;
    z.glow = float(look & 255u) / 255.0;
    float present = params_get(params, SMOOTH_MIST_0 + zone);
    float rim = max(length(cameraOrigin.xz - z.center.xz) - z.radius, 0.0);
    float near = 1.0 - smoothstep(MIST_ZONE_RANGE * 0.7, MIST_ZONE_RANGE * 0.95, rim);
    z.strength = z.radius > 0.5 && z.thickness > 0.1 && z.density > 0.0 ? present * near : 0.0;
    // each zone drifts its own way, picked from where it is
    int heading = int(fract(sin(dot(z.center.xz, vec2(12.9898, 78.233))) * 43758.5453) * 8.0) & 7;
    float cycle = seconds / 1200.0;
    float period = 32.0 * MIST_BILLOW_BLOCKS;
    vec2 along = MIST_HEADINGS[heading] / 5.0 * MIST_DRIFT_PERIODS;
    z.drift = vec3(along.x, MIST_CHURN_PERIODS, along.y) * period * cycle;
    z.fray = vec3(0.0, MIST_FRAY_PERIODS * 32.0 * MIST_DETAIL_BLOCKS * cycle, 0.0);
    return z;
}

vec4 mist_noise_slice(sampler2D noise, vec2 xy, float slice) {
    vec2 tile = vec2(mod(slice, 8.0), floor(slice / 8.0)) * 34.0;
    return texture(noise, (tile + 1.0 + xy) / MIST_NOISE_ATLAS);
}

/** The baked noise at `p` (noise texels), wrapping every 32 on every axis. */
vec4 mist_noise(sampler2D noise, vec3 p) {
    p = mod(p, 32.0);
    float z = p.z - 0.5;
    float z0 = floor(z);
    return mix(mist_noise_slice(noise, p.xy, mod(z0 + 32.0, 32.0)), mist_noise_slice(noise, p.xy, mod(z0 + 1.0, 32.0)), z - z0);
}

/** The ray's way through a zone's bounds: x enter, y leave (no hit when y <= x). */
vec2 mist_zone_span(MistZone z, vec3 origin, vec3 direction) {
    vec3 lo = vec3(z.center.x - z.radius, z.center.y - 0.15 * z.thickness, z.center.z - z.radius);
    vec3 hi = vec3(z.center.x + z.radius, z.center.y + z.thickness, z.center.z + z.radius);
    vec3 inverse = 1.0 / (abs(direction) + 1e-6) * sign(direction + 1e-7);
    vec3 t0 = (lo - origin) * inverse;
    vec3 t1 = (hi - origin) * inverse;
    vec3 near = min(t0, t1);
    vec3 far = max(t0, t1);
    return vec2(max(max(max(near.x, near.y), near.z), 0.0), min(min(far.x, far.y), far.z));
}

/** Extinction per block at world point `p`. `detail` adds the fine fraying (near the eye only). */
float mist_density(MistZone z, vec3 p, sampler2D noise, float detail) {
    float h = (p.y - z.center.y) / z.thickness;
    vec2 offset = p.xz - z.center.xz;
    float r2 = dot(offset, offset) / (z.radius * z.radius);
    if (h < -0.15 || h > 1.0 || r2 > 1.0) {
        return 0.0;
    }
    vec3 q = p - z.drift;
    vec4 n = mist_noise(noise, q / MIST_BILLOW_BLOCKS);
    // a ragged rim, and a soft floor just under the level it lies on
    float rim = 1.0 - smoothstep(0.45, 1.0, sqrt(r2) + (n.b - 0.5) * 0.4);
    float profile = exp(-max(h, 0.0) * 2.0) * smoothstep(-0.15, 0.05, h);
    // whole at the bottom; higher up only the tops of the billows reach, which heaps the upper surface
    float shape = n.r;
    if (detail > 0.0) {
        float fray = mist_noise(noise, (q - z.fray) / MIST_DETAIL_BLOCKS).g;
        shape -= (1.0 - fray) * 0.3 * detail;
    }
    float threshold = mix(-0.25, 0.6, h);
    float coverage = smoothstep(threshold, threshold + 0.3, shape);
    return z.density * MIST_EXTINCTION * profile * rim * coverage;
}

/** The light falling on the mist, shared by every sample along a ray. */
struct MistLight {
    vec3 direction;   // toward the sun (or the moon at night)
    vec3 direct;      // sun or moon light, linear
    vec3 ambient;     // the sky's light, linear
    float forward;    // how much brighter the mist is looking toward the light (its phase)
};

MistLight mist_light(LightState state, vec3 sun, vec3 view, vec3 skyColor) {
    MistLight light;
    bool moonLit = sun.y < -0.02;
    light.direction = moonLit ? -sun : sun;
    vec3 tint = mix(vec3(1.0, 0.97, 0.93), state.sunColor / 0.58597, 0.5 + 0.5 * (1.0 - smoothstep(0.05, 0.4, sun.y)));
    light.direct = moonLit ? vec3(0.32, 0.4, 0.62) * 0.035 * state.moonVisibility : tint * state.sunVisibility * ATMOS_CLOUD_SUN * 0.8;
    light.direct *= 1.0 - state.rain * 0.85;
    float facing = max(dot(view, light.direction), 0.0);
    light.forward = 0.55 + MIST_FORWARD * pow(facing, 6.0) + 0.4 * pow(facing, 2.0);
    float daylight = max(state.sunVisibility, 0.02);
    light.ambient = mix(ATMOS_CLOUD_SHADOW * daylight, skyColor, 0.6) * MIST_AMBIENT;
    light.ambient = mix(light.ambient, vec3(dot(light.ambient, vec3(0.2126, 0.7152, 0.0722))), state.rain * 0.7);
    return light;
}

/** What one sample of mist sends toward the eye, linear: `shadow` is how much direct light reaches it (0 to 1),
 *  `height` how far up the bank it is (0 at the floor, 1 at the top). */
vec3 mist_radiance(MistZone z, MistLight light, float shadow, float height) {
    vec3 lit = light.direct * shadow * light.forward + light.ambient * mix(0.6, 1.0, clamp(height, 0.0, 1.0));
    return z.albedo * (lit + MIST_NIGHT_FLOOR) + z.albedo * z.glow * MIST_GLOW;
}

#endif
