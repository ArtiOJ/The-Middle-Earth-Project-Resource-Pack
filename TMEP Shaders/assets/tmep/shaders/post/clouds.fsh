#version 330
#extension GL_ARB_separate_shader_objects : require

#define CAMERA_FROM_QUAD

#include <tmep:water_post.glsl>
#include <tmep:atmosphere.glsl>
#include <tmep:settings.glsl>
#include <tmep:look_settings.glsl>
#include <tmep:shader_params.glsl>
#include <tmep:regions.glsl>
#include <tmep:mordor.glsl>

uniform sampler2D InSampler;
uniform sampler2D ParamsSampler;
uniform sampler2D DepthSampler;
uniform sampler2D HistorySampler;
uniform sampler2D WeatherSampler;

layout(location = 0) in vec2 texCoord;
layout(location = 20) flat in vec4 previousCamera[4];

// Clouds.w switches to the cheap sheet: Clouds.x slices through the cloud layer and no towers. With history on
// (Clouds.z) the slices shift a little every frame and the frames are averaged, which steadies distant cloud.
#define CLOUD_SHEET (Clouds.w > 0.5)

const float CLOUD_HIDDEN_REFRESH = 0.05;
const float CLOUD_REFRESH_TILE = 16.0;

layout(std140) uniform SkyConfig {
    vec4 Clouds;
};

layout(location = 0) out vec4 fragColor;

float mordorAmount = 0.0;
float mordorWastes = 0.0;
RegionLook cloudLook;

vec4 traceClouds(Camera camera, vec3 direction, float limit, int steps) {
    LightState state = atmos_state(camera);
    atmos_apply_weather(WeatherSampler, state);
    if (mordorAmount > 0.001) {
        // the ash deck: the coverage and gloom of a storm, without its rain
        state.rain = max(state.rain, mix(0.92, 0.55, mordorWastes) * mordorAmount);
        atmosStorm = max(atmosStorm, mix(0.6, 0.2, mordorWastes) * mordorAmount);
    }
    region_sky_state(cloudLook, state);
    vec3 sun = camera_sun_direction(camera);
    vec3 skyLinear = atmos_sky_smooth(direction, sun, state);
    float time = GameTime * 1200.0 * Clouds.y;
    vec4 puffs = atmos_clouds(camera_world_origin(), direction, limit, time, sun, state, steps, skyLinear);
    vec4 clouds = puffs;
    if (!CLOUD_SHEET) {
        vec4 towers = atmos_towers(camera_world_origin(), direction, limit, time, sun, state, skyLinear);
        if (camera_world_origin().y < ATMOS_OVERCAST_HEIGHT) {
            towers *= 1.0 - atmos_overcast(camera_world_origin(), direction, time, sun, state, skyLinear).a;
        }
        clouds = vec4(puffs.rgb + towers.rgb * (1.0 - puffs.a), puffs.a + towers.a * (1.0 - puffs.a));
        clouds.rgb += atmos_cloud_optics(direction, sun, state, clouds.a) * clouds.a;
    }
    clouds.rgb = atmos_shadow_tint(clouds.rgb, atmos_earth_shadow(direction, sun) * 0.85);
    if (clouds.a <= 0.001) {
        return vec4(0.0);
    }
    return vec4(light_tonemap(clouds.rgb / clouds.a) * clouds.a, clouds.a);
}

void main() {
    fragColor = vec4(0.0);
    int steps = int(Clouds.x);
    if (steps <= 0) {
        return;
    }
    Camera camera = camera_load(InSampler);
    if (!camera.valid || !camera.skyValid || camera.underwater) {
        return;
    }
#if MORDOR_LOOK
    mordorAmount = params_mordor(ParamsSampler);
    mordorWastes = params_mordor_wastes(ParamsSampler);
#endif
    cloudLook = region_look(ParamsSampler);
#if MORDOR_LOOK
    if (mordorAmount > 0.001) {
        // the ash plain's cloud is smoke lit from below by the Mountain; the wastes' is dust with little fire in it
        atmosCloudSmoke = mordorAmount * mix(1.0, 0.45, mordorWastes);
        vec2 crater = params_landmark_or(vec2(MORDOR_MOUNTAIN_X, MORDOR_MOUNTAIN_Z));
        atmosCloudGlowOrigin = vec3(crater.x, MORDOR_MOUNTAIN_Y, crater.y);
        atmosCloudGlow = mordorAmount * (1.0 - 0.75 * mordorWastes) * 4.0 * mordor_pulse(GameTime * 1200.0);
    }
#endif
    ivec2 screen = textureSize(DepthSampler, 0);
    ivec2 pixel = clamp(ivec2(texCoord * vec2(screen)), ivec2(0), screen - 1);
    float depth = water_post_scene_depth(DepthSampler, pixel);
    vec3 direction = camera_ray(camera, texCoord);
    // like the sky pass, judge sky-or-land beside a raindrop, not on it: on the drop it read as distant land, which
    // hazed the drops above the horizon band (where the haze is lighter than the sky) and made a line there
    bool distantTerrain = depth <= 0.0 && !camera_open_sky(camera, direction, depth, InSampler, water_post_scene_pixel(DepthSampler, pixel));
    float limit = depth > 0.0 ? length(camera_relative(camera, texCoord, depth)) : (distantTerrain ? 256.0 : 1e5);
    bool hidden = limit < 150.0;
    if (CLOUD_SHEET && hidden) {
        return;
    }

    // a particle in front of the sky is not land: the clouds behind it are traced in full (the sky pass keeps the
    // particle on top of them)
    if (distantTerrain && camera_particle_over_sky(camera, InSampler, DepthSampler, pixel, screen)) {
        distantTerrain = false;
        limit = 1e5;
    }
    float weight = 0.0;
    vec4 history = vec4(0.0);
    if (previousCamera[0].w > 0.5) {
        vec3 clip = vec3(dot(previousCamera[0].xyz, direction), dot(previousCamera[1].xyz, direction), dot(previousCamera[2].xyz, direction));
        if (clip.z > 1e-4) {
            vec2 uv = clip.xy / clip.z * 0.5 + 0.5;
            if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0)))) {
                float moved = length(camera_world_origin() - previousCamera[3].xyz);
                weight = Clouds.z * exp(-moved * 0.35);
                history = texture(HistorySampler, uv);
                history.rgb *= history.a;
            }
        }
    }
    // Refresh whole tiles rather than scattered pixels: the GPU shades pixels in groups, and one traced pixel
    // makes its whole group wait for the trace.
    vec2 tile = floor(gl_FragCoord.xy / CLOUD_REFRESH_TILE);
    bool refresh = fract(GameTime * 24000.0 * 7.31 + atmos_hash(tile * 1.37 + 5.7)) < CLOUD_HIDDEN_REFRESH * (1.0 + 3.0 * mordorAmount);
    if (hidden && weight > 0.0 && !refresh) {
        fragColor = history.a > 1e-4 ? vec4(history.rgb / history.a, history.a) : vec4(0.0);
        return;
    }
    // interleaved gradient noise rather than a per-pixel hash: neighbouring pixels get evenly spread offsets, so the
    // small blur after this pass cancels most of the noise instead of leaving it to shimmer from frame to frame
    float spread = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
    atmosJitter = CLOUD_SHEET && Clouds.z <= 0.0 ? 0.5 : fract(spread + GameTime * 24000.0 * 0.7548777);
    vec4 current = traceClouds(camera, direction, hidden ? 1e5 : limit, steps);
    // something in front of the clouds (a mob, a particle) leaves a hole in them where it was; with the frames blended
    // to hide the noise that hole faded out slowly and dragged a trail behind everything moving. A hole is a far
    // bigger drop than the noise, so a big gap between the remembered coverage and the traced one closes at once
    if (history.a < current.a - 0.2) {
        weight = min(weight, 0.35);
    }
    vec4 blended = mix(current, history, weight);
    fragColor = blended.a > 1e-4 ? vec4(blended.rgb / blended.a, blended.a) : vec4(0.0);
}
