#version 330
#extension GL_ARB_separate_shader_objects : require

#define CAMERA_FROM_QUAD

// The mist zones (include/mist_zones.glsl), marched at a reduced resolution: each ray steps through the zones it
// crosses, lighting every sample by the sun or moon (dimmed by the mist between it and the light) and the sky.
// Out: the mist's colour in display space, premultiplied by its opacity, for post/regions.fsh to lay over the scene.
// With history on (Mist.z) the samples shift a little every frame and the frames are blended, the way the clouds do.

#include <tmep:water_post.glsl>
#include <tmep:mist_zones.glsl>

uniform sampler2D InSampler;
uniform sampler2D DepthSampler;
uniform sampler2D ParamsSampler;
uniform sampler2D HistorySampler;
uniform sampler2D NoiseSampler;

layout(location = 0) in vec2 texCoord;
layout(location = 20) flat in vec4 previousCamera[5];

// Mist.x samples along a ray (0 turns the mist off), Mist.y samples toward the light for its shadow (0 to 2),
// Mist.z how much of the last frame is kept (0: none, and the samples hold still), Mist.w the fraying detail (0 or 1)
layout(std140) uniform MistConfig {
    vec4 Mist;
};

layout(location = 0) out vec4 fragColor;

const float MIST_MARCH_LIMIT = 384.0;

float marchLight = 1.0;
vec3 marchColor = vec3(0.0);
float marchDistance = 0.0;
float marchWeight = 0.0;

void march(MistZone zone, MistLight light, vec3 origin, vec3 direction, vec2 span, float limit, float jitter) {
    float enter = span.x;
    float reach = min(min(span.y, limit) - enter, MIST_MARCH_LIMIT);
    if (reach <= 0.0 || zone.strength <= 0.001 || marchLight < 0.02) {
        return;
    }
    int steps = int(Mist.x);
    float stepSquared = float(steps * steps);
    for (int i = 0; i < 32; i++) {
        if (i >= steps) {
            break;
        }
        // samples crowd toward the near end, where the mist's shapes are big on screen
        float u = (float(i) + jitter) / float(steps);
        float t = enter + reach * u * u;
        float stepLength = reach * (2.0 * float(i) + 1.0) / stepSquared;
        vec3 p = origin + direction * t;
        float detail = Mist.w * (1.0 - smoothstep(24.0, 64.0, t));
        float sigma = mist_density(zone, p, NoiseSampler, detail) * zone.strength;
        if (sigma < 1e-4) {
            continue;
        }
        float toward;
        if (Mist.y > 1.5) {
            toward = mist_density(zone, p + light.direction * 1.5, NoiseSampler, 0.0) * 3.0
                   + mist_density(zone, p + light.direction * 6.0, NoiseSampler, 0.0) * 7.0;
        } else if (Mist.y > 0.5) {
            toward = mist_density(zone, p + light.direction * 3.0, NoiseSampler, 0.0) * 8.0;
        } else {
            toward = sigma * 6.0;
        }
        toward *= zone.strength;
        // light scattered more than once still gets through thick mist, only softer
        float shadow = 0.7 * exp(-toward) + 0.3 * exp(-toward * 0.25);
        vec3 radiance = mist_radiance(zone, light, shadow, (p.y - zone.center.y) / zone.thickness);
        float absorbed = 1.0 - exp(-sigma * stepLength);
        float share = marchLight * absorbed;
        marchColor += share * radiance;
        marchDistance += share * t;
        marchWeight += share;
        marchLight *= 1.0 - absorbed;
        if (marchLight < 0.02) {
            break;
        }
    }
}

void main() {
    fragColor = vec4(0.0);
    // nothing sent (the usual case): out before anything else is read
    if (Mist.x <= 0.0 || params_get(ParamsSampler, SMOOTH_MIST_0) <= 0.001 && params_get(ParamsSampler, SMOOTH_MIST_1) <= 0.001) {
        return;
    }
    Camera camera = camera_load(InSampler);
    // no daylight to light it by (the Nether, the End, inside lava) or under water: no mist
    if (!camera.valid || !camera.skyValid || camera.underwater) {
        return;
    }
    float seconds = GameTime * 1200.0;
    vec3 origin = camera_world_origin();
    MistZone zones[2];
    zones[0] = mist_zone(InSampler, ParamsSampler, 0, origin, seconds);
    zones[1] = mist_zone(InSampler, ParamsSampler, 1, origin, seconds);
    if (zones[0].strength <= 0.001 && zones[1].strength <= 0.001) {
        return;
    }
    // under a roof or underground the zone above is not here (the camera cannot see whether it is in a cave)
    float open = smoothstep(0.1, 0.5, camera_sky_exposure(InSampler));
    zones[0].strength *= open;
    zones[1].strength *= open;

    ivec2 screen = textureSize(DepthSampler, 0);
    ivec2 pixel = clamp(ivec2(texCoord * vec2(screen)), ivec2(0), screen - 1);
    if (camera_is_data_pixel(pixel)) {
        return;
    }
    float depth = water_post_scene_depth(DepthSampler, pixel);
    vec3 direction = camera_ray(camera, texCoord);
    float limit = 1e5;
    if (depth > 0.0) {
        limit = water_post_is_hand_depth(depth) ? 0.0 : length(camera_relative(camera, texCoord, depth));
    }
    vec2 spans[2];
    spans[0] = mist_zone_span(zones[0], origin, direction);
    spans[1] = mist_zone_span(zones[1], origin, direction);
    bool hits0 = zones[0].strength > 0.001 && spans[0].y > spans[0].x && spans[0].x < limit;
    bool hits1 = zones[1].strength > 0.001 && spans[1].y > spans[1].x && spans[1].x < limit;

    float jitter = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
    if (Mist.z > 0.0) {
        jitter = fract(jitter + GameTime * 24000.0 * 0.7548777);
    }
    vec4 current = vec4(0.0);
    LightState state = atmos_state(camera);
    if (hits0 || hits1) {
        vec3 sun = camera_sun_direction(camera);
        vec3 skyColor = atmos_sky_smooth(normalize(vec3(direction.x, 0.6, direction.z)), sun, state);
        MistLight light = mist_light(state, sun, direction, skyColor);
        // nearer zone first, so the farther one is seen through it
        int first = !hits1 || (hits0 && spans[0].x <= spans[1].x) ? 0 : 1;
        int second = 1 - first;
        if (first == 0 ? hits0 : hits1) {
            march(zones[first], light, origin, direction, spans[first], limit, jitter);
        }
        if (second == 0 ? hits0 : hits1) {
            march(zones[second], light, origin, direction, spans[second], limit, jitter);
        }
        float alpha = 1.0 - marchLight;
        if (alpha > 1e-4) {
            current = vec4(light_tonemap(marchColor / alpha) * alpha, alpha);
            // the air between here and the mist hazes it like everything else at that distance
            float mistDistance = marchDistance / max(marchWeight, 1e-5);
            current *= 1.0 - atmos_haze_amount(mistDistance, origin.y, origin.y + direction.y * mistDistance, state, camera.daytime);
        }
    }

    float weight = 0.0;
    vec4 history = vec4(0.0);
    if (Mist.z > 0.0 && previousCamera[4].w > 0.5) {
        // follow the mist back to where it was on screen last frame (or the surface behind, where there is none)
        float mistDistance = marchWeight > 1e-5 ? marchDistance / marchWeight : min(limit, 64.0);
        vec3 point = direction * mistDistance + previousCamera[4].xyz;
        mat4 previousViewProjection = mat4(previousCamera[0], previousCamera[1], previousCamera[2], previousCamera[3]);
        vec4 clip = previousViewProjection * vec4(point, 1.0);
        if (clip.w > 1e-4) {
            vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
            if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0)))) {
                history = texture(HistorySampler, uv);
                weight = Mist.z * exp(-length(previousCamera[4].xyz) * 0.05);
            }
        }
        // something that moved in front of the mist (or out of the way) changes it far more than the noise does:
        // let that through at once rather than dragging a trail behind it
        if (abs(history.a - current.a) > 0.25) {
            weight = min(weight, 0.3);
        }
    }
    fragColor = mix(current, history, weight);
}
