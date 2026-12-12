#version 330
#extension GL_ARB_separate_shader_objects : require

#define CAMERA_FROM_QUAD

#include <tmep:water_post.glsl>
#include <tmep:atmosphere.glsl>
#include <tmep:shader_params.glsl>
#include <tmep:mordor.glsl>
#include <tmep:regions.glsl>

uniform sampler2D InSampler;
uniform sampler2D DepthSampler;
uniform sampler2D CloudSampler;
uniform sampler2D WeatherSampler;
uniform sampler2D ParamsSampler;

layout(location = 0) in vec2 texCoord;

layout(std140) uniform SkyConfig {
    vec4 Clouds;
};

layout(location = 0) out vec4 fragColor;

vec3 skyNeighbour(ivec2 pixel, ivec2 screen, vec3 fallback) {
    pixel = clamp(pixel, ivec2(0), screen - 1);
    return water_post_scene_depth(DepthSampler, pixel) <= 0.0 ? texelFetch(InSampler, pixel, 0).rgb : fallback;
}

vec3 starLight(ivec2 pixel, ivec2 screen) {
    vec3 center = texelFetch(InSampler, pixel, 0).rgb;
    vec3 around = min(min(skyNeighbour(pixel + ivec2(3, 0), screen, center), skyNeighbour(pixel - ivec2(3, 0), screen, center)),
                      min(skyNeighbour(pixel + ivec2(0, 3), screen, center), skyNeighbour(pixel - ivec2(0, 3), screen, center)));
    return max(center - around, vec3(0.0));
}

void main() {
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    vec4 raw = texelFetch(InSampler, pixel, 0);
    fragColor = raw;
    cameraScreenSize = textureSize(InSampler, 0);
    if (camera_is_data_pixel(pixel)) {
        return;
    }
    ivec2 source = water_post_scene_pixel(DepthSampler, pixel);
    float depth = texelFetch(DepthSampler, source, 0).r;
    vec3 rainLayer = source != pixel ? raw.rgb - texelFetch(InSampler, source, 0).rgb : vec3(0.0);
    Camera camera = camera_load(InSampler);
    if (!camera.valid || !camera.skyValid || camera.underwater) {
        return;
    }
    ivec2 screen = textureSize(DepthSampler, 0);
    vec3 direction = camera_ray(camera, texCoord);
    float limit = depth > 0.0 ? length(camera_relative(camera, texCoord, depth)) : 1e5;
    bool sky = camera_open_sky(camera, direction, depth, InSampler, source);
    if (Clouds.w > 0.5 && water_post_is_rain_depth(texelFetch(DepthSampler, pixel, 0).r)) {
        // debug view: pixels the rain marked in the depth buffer show cyan
        fragColor = vec4(0.0, 1.0, 1.0, 0.0);
        return;
    }
    if (Clouds.w > 0.5 && depth <= 0.0) {
        fragColor = vec4(camera_sky_debug(camera, InSampler, source) * 0.8 + (sky ? vec3(0.0) : vec3(0.2, 0.2, 0.0)), 0.0);
        return;
    }
    int steps = int(Clouds.x);
    // Clouds.z keeps the sky itself, sun, moon, stars, thin high cloud and weather, and drops the extras
    bool lite = Clouds.z > 0.5;
    if (!sky && limit < 150.0) {
        fragColor = vec4(raw.rgb, 0.0);
        return;
    }
    LightState state = atmos_state(camera);
    atmos_apply_weather(WeatherSampler, state);
    atmosAuroraForce = params_get(ParamsSampler, SMOOTH_AURORA);
    float eerie = params_get(ParamsSampler, SMOOTH_EERIE);
    float mordor = 0.0;
    float wastes = 0.0;
#if MORDOR_LOOK
    mordor = params_mordor(ParamsSampler);
    wastes = params_mordor_wastes(ParamsSampler);
    if (mordor > 0.001) {
        // the smoke behaves like a storm deck: full overcast, dimmed sun, stars and moon smothered; the dust of
        // the wastes is a thinner, broken deck
        state.rain = max(state.rain, mix(0.92, 0.55, wastes) * mordor);
        atmosStorm = max(atmosStorm, mix(0.6, 0.2, wastes) * mordor);
        atmosAuroraForce = 0.0;
        eerie *= 1.0 - mordor;
    }
#endif
    RegionLook look = region_look(ParamsSampler);
    region_sky_state(look, state);
    float seconds = GameTime * 1200.0;
    vec3 sun = camera_sun_direction(camera);
    vec3 skyLinear = atmos_sky(direction, sun, state);
    vec3 origin = camera_world_origin();
    float time = GameTime * 1200.0 * Clouds.y;
    vec4 clouds = texture(CloudSampler, texCoord);
    RegionPixel px = region_pixel(origin, direction, direction * min(limit, 1e4), depth > 0.0, texCoord, 1.0);
    if (sky) {
        vec4 cirrus = steps > 0 ? atmos_cirrus(origin, direction, time, sun, state) : vec4(0.0);
        vec4 alto = steps > 0 && !lite ? atmos_altocumulus(origin, direction, time, sun, state, skyLinear) : vec4(0.0);
        float cirrusRegion = lite ? 0.0 : atmos_region_cirrus(origin.xz + normalize(vec3(sun.x, 0.0, sun.z) + 1e-4).xz * 2000.0, time);
        vec4 contrail = lite ? vec4(0.0) : atmos_contrail(direction, sun, state, time);
        vec3 deckDirection = direction.y < 0.0 && origin.y < ATMOS_OVERCAST_HEIGHT ? normalize(vec3(direction.x, 0.0, direction.z) + vec3(1e-4, 0.0, 0.0)) : direction;
        vec4 overcast = atmos_overcast(origin, deckDirection, time, sun, state, skyLinear);
        float veil = (1.0 - max(clouds.a, 0.0)) * (1.0 - overcast.a);
        float aboveHorizon = smoothstep(-0.012, 0.004, direction.y);
        vec3 background = skyLinear + ((atmos_celestial(direction, sun, state) + atmos_aurora(origin, direction, sun, state, GameTime * 1200.0)) * veil * veil * veil + (lite ? vec3(0.0) : atmos_optics(direction, sun, state, cirrusRegion) * (1.0 - overcast.a * 0.35))) * aboveHorizon;
        background = background * (1.0 - contrail.a) + contrail.rgb;
        background = background * (1.0 - cirrus.a) + cirrus.rgb;
        background = background * (1.0 - alto.a) + alto.rgb;
        background = mix(background, overcast.rgb, overcast.a);
        vec3 lightning = atmos_lightning(direction, GameTime * 1200.0) * overcast.a;
#if MORDOR_LOOK
        // the flashes inside the ash cloud are orange, not blue
        lightning = mix(lightning, lightning * vec3(1.3, 0.55, 0.25), mordor);
        if (mordor > 0.001) {
            background = mordor_lid(background, origin, direction, sun, seconds, mordor, wastes);
        }
#endif
        background = region_sky(look, background, px, sun);
        float deckShadow = smoothstep(0.02, 0.45, state.rain) * mix(0.38, 0.55, atmosStorm);
        vec3 cloudColor = mix(clouds.rgb, vec3(dot(clouds.rgb, vec3(0.2126, 0.7152, 0.0722))), deckShadow) * (1.0 - deckShadow) + light_tonemap(lightning * 0.7);
#if MORDOR_LOOK
        if (mordor > 0.001) {
            cloudColor = mordor_cloud(cloudColor, origin, direction, seconds, mordor, wastes);
        }
#endif
        cloudColor = region_cloud(look, cloudColor, px);
        if (eerie > 0.001) {
            float eerieLuma = dot(background, vec3(0.2126, 0.7152, 0.0722));
            float low = 1.0 - smoothstep(0.0, 0.45, direction.y);
            background = mix(background, vec3(eerieLuma) * mix(vec3(1.1, 0.42, 0.22), vec3(1.5, 0.55, 0.2), low) * mix(0.55, 0.9, low), eerie * 0.85);
            cloudColor = mix(cloudColor, vec3(dot(cloudColor, vec3(0.2126, 0.7152, 0.0722))) * vec3(0.95, 0.62, 0.5) * 0.7, eerie * 0.8);
        }
        vec3 color = mix(light_tonemap(background + lightning), cloudColor, clouds.a);
        vec4 birds = lite || mordor > 0.5 ? vec4(0.0) : atmos_birds(direction, time);
        color = mix(color, birds.rgb, birds.a);
        // the drops were drawn over the vanilla sky, which is not the sky shown here: adding their difference back
        // turned them dark where the vanilla sky was brighter than a drop (high up) and light lower down. Use the
        // difference only as how much drop there is, and draw drops a little lighter than this sky everywhere
        // how strong the drop is: the change it made to the vanilla sky behind it, over how far its own colour (set
        // in core/particle.fsh: pale, dimmed by the light) is from that sky. Judging by the change alone made drops
        // over the pale horizon band look faint and the same drops higher up strong, with a line between
        vec3 behind = raw.rgb - rainLayer;
        vec3 dropColor = vec3(0.86, 0.89, 0.95) * mix(0.22, 1.0, max(state.sunVisibility, state.moonVisibility * 0.3));
        float drop = clamp(length(rainLayer) / max(length(dropColor - behind), 0.08), 0.0, 0.55);
        vec3 streak = color * 1.3 + vec3(0.03, 0.032, 0.036) * mix(0.25, 1.0, state.sunVisibility);
        color = mix(color, streak, drop);
        fragColor = vec4(color, (1.0 - clouds.a) * (1.0 - alto.a * 0.8) * (1.0 - overcast.a));
    } else if (depth <= 0.0 && camera_particle_over_sky(camera, InSampler, DepthSampler, pixel, screen)) {
        // a particle in front of the sky stays on top of the clouds behind it
        fragColor = vec4(raw.rgb, 0.0);
    } else if (depth <= 0.0) {
        float height = max(camera_world_origin().y - 63.0, 1.0);
        float estimated = direction.y < -0.002 ? height / -direction.y : 1e4;
        float reach = smoothstep(180.0, 900.0, estimated);
        float night = mix(1.0, mix(0.7, 0.4, reach), state.moonVisibility) * mix(1.0, 0.8, state.rain);
        vec3 distant = raw.rgb * night;
        float deckShadow = smoothstep(0.02, 0.45, state.rain) * mix(0.38, 0.55, atmosStorm);
        vec3 cloudColor = mix(clouds.rgb, vec3(dot(clouds.rgb, vec3(0.2126, 0.7152, 0.0722))), deckShadow) * (1.0 - deckShadow);
#if MORDOR_LOOK
        if (mordor > 0.001) {
            cloudColor = mordor_cloud(cloudColor, origin, direction, seconds, mordor, wastes);
        }
#endif
        cloudColor = region_cloud(look, cloudColor, px);
        fragColor = vec4(mix(distant, cloudColor, clouds.a), 0.0);
    } else if (clouds.a > 0.001) {
        float deckShadow = smoothstep(0.02, 0.45, state.rain) * mix(0.38, 0.55, atmosStorm);
        vec3 cloudColor = mix(clouds.rgb, vec3(dot(clouds.rgb, vec3(0.2126, 0.7152, 0.0722))), deckShadow) * (1.0 - deckShadow);
#if MORDOR_LOOK
        if (mordor > 0.001) {
            cloudColor = mordor_cloud(cloudColor, origin, direction, seconds, mordor, wastes);
        }
#endif
        cloudColor = region_cloud(look, cloudColor, px);
        fragColor = vec4(mix(raw.rgb, cloudColor, clouds.a), 0.0);
    } else {
        fragColor = vec4(raw.rgb, 0.0);
    }
}
