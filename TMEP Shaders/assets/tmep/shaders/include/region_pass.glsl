#ifndef TMEP_REGION_PASS_GLSL
#define TMEP_REGION_PASS_GLSL

// The region fog and each region look's world-space haze, applied to one pixel's colour, in its own small pass
// (post/regions.fsh) right after haze. Never put this inside another pass: the looks' code is large, and a GPU sizes
// a shader for its largest path even when that path never runs. Carried in haze it slowed haze by ~0.13 ms
// everywhere; carried in seam it slowed seam by ~0.27 ms; on its own it costs ~0.09 ms (one copy) outside regions.
// Needs CAMERA_FROM_QUAD and a camera from camera_load().

#include <tmep:water_post.glsl>
#include <tmep:atmosphere.glsl>
#include <tmep:shader_params.glsl>
#include <tmep:mordor.glsl>
#include <tmep:regions.glsl>
#include <tmep:venom.glsl>

vec3 region_pass(Camera camera, ivec2 pixel, vec2 texCoord, vec3 color, sampler2D DepthSampler, sampler2D SceneSampler, sampler2D SkySampler, sampler2D ParamsSampler) {
    float regionFog = params_get(ParamsSampler, SMOOTH_FOG_DENSITY);
    RegionLook look = region_look(ParamsSampler);
    bool regionOn = region_active(look);
    float venom = params_get(ParamsSampler, SMOOTH_VENOM);
    if (regionFog <= 0.001 && !regionOn && venom <= 0.001) {
        return color;
    }
    float depth = water_post_scene_depth(DepthSampler, pixel);
    vec3 direction = camera_ray(camera, texCoord);
    // the surface and which way it faces, worked out here in uniform control flow so the derivatives are sound
    vec3 surfacePoint = depth > 0.0 ? camera_relative(camera, texCoord, depth) : direction * 1000.0;
    vec3 surfaceNormal = normalize(cross(dFdx(surfacePoint), dFdy(surfacePoint)) + vec3(0.0, 1e-6, 0.0));
    LightState state = atmos_state(camera);
    vec3 sun = camera_sun_direction(camera);
    // like the sky pass, judge sky-or-land beside a raindrop, not on it: on the drop it read as distant land, which
    // hazed the drops above the horizon band (where the haze is lighter than the sky) and made a line there
    bool distantTerrain = depth <= 0.0 && !camera_open_sky(camera, direction, depth, SceneSampler, water_post_scene_pixel(DepthSampler, pixel));
    float estimated = direction.y < -0.002 ? min(max(camera_world_origin().y - 63.0, 1.0) / -direction.y, 1200.0) : 1200.0;
    RegionPixel px;
    if (regionOn) {
        bool hasSurface = depth > 0.0 || distantTerrain;
        px = region_pixel(camera_world_origin(), direction, depth > 0.0 ? camera_relative(camera, texCoord, depth) : direction * (distantTerrain ? estimated : 1e4), hasSurface, texCoord, camera_sky_exposure(SkySampler));
    }

#if MORDOR_LOOK
    // the Mountain's fire lights the land around it (the wastes far off get little of it)
    float fireLand = max(params_mordor(ParamsSampler) * (1.0 - 0.7 * params_mordor_wastes(ParamsSampler)), params_mount_doom(ParamsSampler));
    if (fireLand > 0.001 && depth > 0.0) {
        color = mordor_firelight(color, camera_world_origin(), surfacePoint, surfaceNormal, GameTime * 1200.0, fireLand);
    }
#endif
    if (regionFog > 0.001) {
        float fogDistance = depth > 0.0 ? length(camera_relative(camera, texCoord, depth)) : (distantTerrain ? estimated : 1e4);
        float amount = depth > 0.0 || distantTerrain ? 1.0 - exp(-fogDistance * regionFog * 0.06) : min(regionFog * 1.6, 0.92);
        float light = mix(0.1, 1.0, state.sunVisibility) * (1.0 - state.rain * 0.35) + state.moonVisibility * 0.05;
#if MORDOR_LOOK
        float fireLit = params_mount_doom(ParamsSampler);
        if (fireLit > 0.001) {
            // smoke lit from below by the fire, brighter low in the view, surging with it
            float fromBelow = mix(1.3, 0.6, smoothstep(-0.3, 0.3, direction.y));
            light = mix(light, (0.55 + 0.45 * mordor_pulse(GameTime * 1200.0)) * fromBelow, fireLit);
        }
#endif
        vec3 fogColor = params_fog_color(ParamsSampler);
        if (regionOn) {
            region_fog(look, fogColor, light, px, state);
        }
        color = mix(color, fogColor * light, clamp(amount, 0.0, 1.0));
    }
#if MORDOR_LOOK
    if (fireLand > 0.001) {
        // the air over the crater glows, lit by the fire inside it: drawn after the fog so it carries through the haze,
        // over the sky and over anything at the Mountain or beyond it (far terrain included), not over what is nearer
        vec2 craterXZ = params_landmark_or(vec2(MORDOR_MOUNTAIN_X, MORDOR_MOUNTAIN_Z));
        float craterDistance = length(craterXZ - camera_world_origin().xz);
        // far terrain has no depth: it may well be the Mountain itself, standing between here and the crater, so it
        // never gets this (the glow would sit on the Mountain's face like a sticker)
        float surfaceDistance = depth > 0.0 ? length(surfacePoint) : (distantTerrain ? 0.0 : 1e5);
        // only beyond the crater: the Mountain's own face is nearer than the crater and hides it
        float atOrBeyond = smoothstep(craterDistance + 80.0, craterDistance + 400.0, surfaceDistance);
        vec3 glow = mordor_glow(camera_world_origin(), direction, GameTime * 1200.0);
        vec3 air = sqrt(glow / (1.0 + glow.r)) * vec3(1.0, 0.78, 0.52) * 0.85 * fireLand * atOrBeyond;
        color = 1.0 - (1.0 - color) * (1.0 - clamp(air, 0.0, 1.0));
    }
#endif
    if (regionOn) {
        vec3 regional = region_haze(look, color, px, state, sun);
        // beyond the loaded terrain the "ground" is only a guess: a look's mist there would end in a hard line at
        // the horizon, so it thins out toward the horizon instead
        color = depth > 0.0 ? regional : mix(color, regional, smoothstep(0.0, 0.12, -direction.y));
    }
    if (venom > 0.001) {
        // the bitten player's sight shortens in the world: last, over the region's own fog and haze
        color = venom_murk(color, venom, depth > 0.0 ? length(surfacePoint) : (distantTerrain ? estimated : 1e4), GameTime * 1200.0);
    }
    return color;
}

#endif
