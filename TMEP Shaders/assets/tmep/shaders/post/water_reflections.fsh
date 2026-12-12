#version 330
#extension GL_ARB_separate_shader_objects : require

#define CAMERA_FROM_QUAD

#include <tmep:water_post.glsl>
#include <tmep:reflection_memory.glsl>

uniform sampler2D InSampler;
uniform sampler2D DepthSampler;
uniform sampler2D RipplesSampler;
uniform sampler2D ProbeSampler;
uniform sampler2D HistorySampler;

layout(location = 0) in vec2 texCoord;

layout(std140) uniform ReflectionConfig {
    vec4 Reflection;
    vec4 Surface;
    vec4 Sky;
};

layout(location = 0) out vec4 fragColor;

const int OCCLUDER_OFFSETS[5] = int[](0, 2, -2, 4, -4);

float reflectionOriginDistance = 0.0;
float reflectionNearestDistance = 0.0;

float reflectionOriginHorizontal = 0.0;

// Set when something standing in front of the water covered the spot the reflection needed. Water that found
// nothing to reflect falls back on what it remembers (see reflection_memory.glsl): for a long time and blurred
// when it was blocked, briefly otherwise, which also steadies reflections that flicker in and out.
bool reflectionBlocked = false;
layout(location = 20) flat in vec4 previousCamera[5];

float sceneBehind(Camera camera, vec2 uv, vec3 point, ivec2 screen, out bool usable) {
    ivec2 center = clamp(ivec2(uv * vec2(screen)), ivec2(0), screen - 1);
    float pointDistance = length(point);
    usable = false;
    for (int i = 0; i < 5; i++) {
        ivec2 pixel = clamp(center + ivec2(OCCLUDER_OFFSETS[i], 0), ivec2(0), screen - 1);
        float depth = water_post_scene_depth(DepthSampler, pixel);
        if (depth <= 0.0 || water_post_is_water_depth(depth) || water_post_is_hand_depth(depth) || camera_is_data_pixel(pixel)) {
            return -1e9;
        }
        vec2 sampleUv = (vec2(pixel) + 0.5) / vec2(screen);
        vec3 scenePoint = camera_relative(camera, sampleUv, depth);
        if (scenePoint.y + camera_world_origin().y > Sky.x - Sky.z) {
            return -1e9;
        }
        float sceneDistance = length(scenePoint);
        if (sceneDistance < reflectionOriginDistance * 0.9 || length(scenePoint.xz) < reflectionOriginHorizontal - 0.3) {
            reflectionBlocked = true;
            return -1e9;
        }
        if (sceneDistance < reflectionNearestDistance) {
            return -1e9;
        }
        if (sceneDistance > pointDistance * 0.5 || i == 4) {
            usable = true;
            return pointDistance - sceneDistance;
        }
    }
    return -1e9;
}

void main() {
    fragColor = vec4(0.0);
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    if (!water_post_is_water_pixel(DepthSampler, pixel)) {
        return;
    }
    Camera camera = camera_load(InSampler);
    if (!camera.valid || camera_is_data_pixel(pixel)) {
        return;
    }

    ivec2 screen = textureSize(DepthSampler, 0);
    float depth = water_post_scene_depth(DepthSampler, pixel);
    vec3 origin = camera_relative(camera, texCoord, depth);
    reflectionOriginHorizontal = length(origin.xz);
    float distance = length(origin);
    reflectionOriginDistance = distance;
    vec3 viewDirection = origin / distance;
    vec3 world = origin + camera_world_origin();

    float distortion = Surface.x * exp(-distance / Surface.z) * (1.0 - water_post_grazing(viewDirection) * 0.85);
    vec2 gradient = water_post_ripple_gradient(RipplesSampler, world.xz, GameTime * 1200.0) * distortion;
    vec3 normal = normalize(vec3(-gradient.x, 1.0, -gradient.y));
    vec3 direction = reflect(viewDirection, normal);
    direction = normalize(vec3(direction.x, max(direction.y, 0.02), direction.z));

    float nv = max(dot(normal, -viewDirection), 0.0);
    float fresnel = WATER_F0 + (1.0 - WATER_F0) * pow(1.0 - nv, 5.0);
    mat4 viewProjection = camera.projection * camera.view;

    float stepLength = Reflection.w;
    float travelled = 0.15 + fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) * Reflection.w;
    bool hit = false;
    bool exited = false;
    vec2 hitUv = vec2(0.0);
    vec2 lastUv = vec2(-1.0);
    // Sky.w: no march, two looks. The first guesses a distance along the reflected ray and reads how far away
    // the scene really is there; the second looks again at that corrected distance and takes what it finds.
    // In this mode Reflection.z is how many blocks above the water still reflect: taller things fade out towards
    // their tops, which keeps reflections short and hides where the guess is least reliable.
    bool guessed = Sky.w > 0.5;
    int steps = guessed ? 0 : int(Reflection.z);
    float heightFade = 1.0;
    float guess = clamp(distance * Reflection.w, 1.0, Reflection.y);
    vec2 lookedAt = vec2(-1.0);
    for (int i = 0; i < 2 && guessed && !hit; i++) {
        vec3 rayPoint = origin + direction * guess;
        bool guessVisible;
        vec2 guessUv = water_post_project(viewProjection, rayPoint, guessVisible);
        if (!guessVisible) {
            break;
        }
        lookedAt = guessUv;
        ivec2 guessPixel = clamp(ivec2(guessUv * vec2(screen)), ivec2(0), screen - 1);
        float guessDepth = water_post_scene_depth(DepthSampler, guessPixel);
        if (guessDepth <= 0.0) {
            break;
        }
        if (water_post_is_water_depth(guessDepth) || water_post_is_hand_depth(guessDepth) || camera_is_data_pixel(guessPixel)) {
            // still over open water: whatever is reflected lies further along
            guess = min(guess * 4.0, Reflection.y);
            continue;
        }
        vec3 guessPoint = camera_relative(camera, guessUv, guessDepth);
        // Something standing between the camera and this water covers that spot on screen. It is not on the
        // reflected ray, and what is behind it cannot be seen, so this water falls back to sky like its neighbours.
        if (length(guessPoint) < distance * 0.9 || length(guessPoint.xz) < reflectionOriginHorizontal - 0.3) {
            reflectionBlocked = true;
            break;
        }
        bool agrees = length(guessPoint - rayPoint) < guess * 0.2 + 1.5;
        if (i == 1 || agrees) {
            // a bank is barely higher than the water, so anything not below the surface counts
            if (guessPoint.y > origin.y - 0.25) {
                hit = true;
                hitUv = guessUv;
                travelled = guess;
                heightFade = 1.0 - smoothstep(Reflection.z * 0.35, Reflection.z, guessPoint.y - origin.y);
            }
            break;
        }
        guess = clamp(length(guessPoint - origin), 0.25, Reflection.y);
    }
    for (int i = 0; i < steps; i++) {
        float previous = travelled;
        travelled += stepLength;
        if (travelled > Reflection.y) {
            break;
        }
        bool visible;
        vec3 point = origin + direction * travelled;
        reflectionNearestDistance = length(origin + direction * previous) - 0.35 - stepLength * 0.15;
        vec2 uv = water_post_project(viewProjection, point, visible);
        if (!visible) {
            exited = true;
            break;
        }
        lastUv = uv;
        bool usable;
        float behind = sceneBehind(camera, uv, point, screen, usable);
        if (usable && behind > 0.0 && behind < min(stepLength * 2.0 + 0.5, max(1.5, length(point) * 0.12))) {
            float low = previous;
            float high = travelled;
            for (int j = 0; j < 6; j++) {
                float middle = (low + high) * 0.5;
                vec3 probe = origin + direction * middle;
                bool probeVisible;
                vec2 probeUv = water_post_project(viewProjection, probe, probeVisible);
                bool probeUsable;
                float probeBehind = sceneBehind(camera, probeUv, probe, screen, probeUsable);
                if (probeUsable && probeBehind > 0.0) {
                    high = middle;
                    uv = probeUv;
                } else {
                    low = middle;
                }
            }
            hit = true;
            hitUv = uv;
            break;
        }
        stepLength *= 1.15;
    }

    float cameraHeight = camera_world_origin().y;
    float parallax = cameraHeight < Sky.x && world.y < Sky.x ? smoothstep(0.0, Sky.y, Sky.x - cameraHeight) : 0.0;
    vec3 skyDirection = direction;
    if (parallax > 0.0 && direction.y > 0.001) {
        vec3 cloudPoint = origin + direction * min((Sky.x - world.y) / direction.y, 4096.0);
        skyDirection = normalize(mix(direction, normalize(cloudPoint), parallax));
    }
    skyDirection = normalize(vec3(skyDirection.x, max(skyDirection.y, 0.02), skyDirection.z));
    vec3 skyPoint = skyDirection * 4096.0;
    // In the guessed mode the water keeps the plain sky colour it was drawn with: no stored sky, no sky or far
    // land copied from the screen. Only what the guess found is added.
    vec4 probe = skyDirection.y > 0.0 && !guessed ? texture(ProbeSampler, water_post_probe_uv(skyDirection)) : vec4(0.0);
    vec3 skyColor = probe.rgb;
    // the probe remembers the last sky it saw, so underground it must not stand in for a blocked view
    float skyWeight = probe.a > 0.5 ? camera_sky_exposure(InSampler) : 0.0;
    if (guessed) {
        // a made-up sky: the horizon colour the game already has, turning bluer towards straight up
        skyColor = camera.fogColor * mix(vec3(1.0), WATER_SKY_ZENITH_TINT / max(WATER_SKY_ZENITH_TINT.b, 1e-3), smoothstep(0.05, 0.7, direction.y));
        skyWeight = camera_sky_exposure(InSampler);
    }

    bool skyVisible;
    vec2 skyUv = water_post_project(viewProjection, skyPoint, skyVisible);
    if (skyVisible && !guessed) {
        ivec2 skyPixel = clamp(ivec2(skyUv * vec2(screen)), ivec2(0), screen - 1);
        float skyDepth = water_post_scene_depth(DepthSampler, skyPixel);
        vec3 skyScenePoint = camera_relative(camera, skyUv, max(skyDepth, 1e-7));
        bool distant = skyDepth <= 0.0 || (!water_post_is_water_depth(skyDepth) && length(skyScenePoint) > Reflection.y && skyScenePoint.y > origin.y + 2.0);
        if (distant && !camera_is_data_pixel(skyPixel)) {
            vec2 skyEdge = min(skyUv, 1.0 - skyUv);
            float screenConfidence = smoothstep(0.0, Surface.y, min(skyEdge.x, skyEdge.y));
            vec3 screenSky = camera_scene_color(InSampler, water_post_scene_pixel(DepthSampler, skyPixel));
            skyColor = skyWeight > 0.0 ? mix(skyColor, screenSky, screenConfidence) : screenSky;
            skyWeight = max(skyWeight, screenConfidence);
        }
    }

    vec3 reflection = skyColor;
    float strength = skyWeight * Surface.w;
    float reach = 1.0 - smoothstep(Reflection.y * 0.6, Reflection.y, travelled);
    if (!hit && exited && lastUv.x >= 0.0) {
        ivec2 edgePixel = water_post_scene_pixel(DepthSampler, clamp(ivec2(lastUv * vec2(screen)), ivec2(0), screen - 1));
        float edgeDepth = water_post_scene_depth(DepthSampler, edgePixel);
        if (edgeDepth > 0.0 && !water_post_is_water_depth(edgeDepth) && !camera_is_data_pixel(edgePixel)) {
            float stretch = 0.75 * reach * smoothstep(0.85, 0.97, lastUv.y) * smoothstep(0.0, Surface.y, min(lastUv.x, 1.0 - lastUv.x));
            reflection = mix(reflection, camera_scene_color(InSampler, edgePixel), stretch);
            strength = mix(strength, Reflection.x, stretch);
        }
    }
    // How much of a real reflection this water ended up with. A hit that was faded out (too tall, at the screen
    // edge, too far) leaves the water showing sky, and counts as finding nothing: it must not replace what the
    // water remembers, and the memory is used for it.
    float found = 0.0;
    if (hit) {
        vec2 edge = min(hitUv, 1.0 - hitUv);
        float confidence = smoothstep(0.0, Surface.y, edge.x) * max(smoothstep(0.0, Surface.y, edge.y), hitUv.y > 0.5 ? 0.75 : 0.0) * reach * heightFade;
        vec3 terrain = camera_scene_color(InSampler, water_post_scene_pixel(DepthSampler, clamp(ivec2(hitUv * vec2(screen)), ivec2(0), screen - 1)));
        reflection = skyWeight > 0.0 ? mix(skyColor, terrain, confidence) : terrain;
        strength = mix(strength, Reflection.x, confidence);
        found = confidence;
    }

    float weight = clamp(fresnel * strength, 0.0, 1.0);
    vec4 result = vec4(reflection * weight, weight);
#ifndef BENCH_NO_REFLECTION_MEMORY
    // The lookup can slip just past the edge of something standing in front of the water and so not notice it.
    // A few depth reads around the spot it looked at catch that, and the water counts as blocked.
    if (!guessed) {
        lookedAt = lastUv;
    }
    if (found < 0.5 && !reflectionBlocked && lookedAt.x >= 0.0) {
        const ivec2 around[4] = ivec2[](ivec2(10, 0), ivec2(-10, 0), ivec2(0, 10), ivec2(0, -10));
        ivec2 looked = ivec2(lookedAt * vec2(screen));
        for (int k = 0; k < 4 && !reflectionBlocked; k++) {
            ivec2 beside = clamp(looked + around[k], ivec2(0), screen - 1);
            float besideDepth = water_post_scene_depth(DepthSampler, beside);
            if (besideDepth > 0.0 && !water_post_is_water_depth(besideDepth)) {
                vec3 besidePoint = camera_relative(camera, (vec2(beside) + 0.5) / vec2(screen), besideDepth);
                reflectionBlocked = length(besidePoint) < distance * 0.9;
            }
        }
    }
    if (found < 0.5 && previousCamera[4].w > 0.5) {
        mat4 previousViewProjection = mat4(previousCamera[0], previousCamera[1], previousCamera[2], previousCamera[3]);
        vec4 clip = previousViewProjection * vec4(origin + previousCamera[4].xyz, 1.0);
        vec2 previousUv = clip.xy / max(clip.w, 1e-4) * 0.5 + 0.5;
        if (clip.w > 1e-4 && all(greaterThan(previousUv, vec2(0.0))) && all(lessThan(previousUv, vec2(1.0)))) {
            ivec2 texel = ivec2(previousUv * vec2(screen));
            vec4 stored = texelFetch(HistorySampler, texel, 0);
            const ivec2 sides[4] = ivec2[](ivec2(1, 1), ivec2(-1, -1), ivec2(1, -1), ivec2(-1, 1));
            // right at the edge of a block the exact spot is often empty while the water next to it remembers
            for (int k = 0; k < 4 && stored.a < 0.5 / 255.0; k++) {
                stored = texelFetch(HistorySampler, clamp(texel + sides[k] * 3, ivec2(0), screen - 1), 0);
            }
            float age = reflection_memory_age(stored.a);
            float keep = reflection_memory_strength(age, reflectionBlocked);
            vec3 remembered = stored.rgb;
            if (keep > 0.0) {
                // the longer it has been remembered, the wider it is blurred
                int reach = 1 + int(age * REFLECTION_MEMORY_BLUR);
                float taps = 1.0;
                for (int k = 0; k < 4; k++) {
                    vec4 beside = texelFetch(HistorySampler, clamp(texel + sides[k] * reach, ivec2(0), screen - 1), 0);
                    if (beside.a > 0.5 / 255.0) {
                        remembered += beside.rgb;
                        taps += 1.0;
                    }
                }
                remembered /= taps;
            }
            float rememberedWeight = clamp(fresnel * Reflection.x, 0.0, 1.0);
            if (reflectionBlocked && keep < 0.999) {
                // Blocked water settles on the average of what water further off is reflecting, and its own
                // memory fades into that instead of into bare sky. Whatever is in the way can be wide, so look
                // out to both sides in growing steps, mostly level with this water, where reflections are most alike.
                const vec2 wide[12] = vec2[](vec2(0.03, 0.0), vec2(-0.03, 0.0), vec2(0.07, 0.004), vec2(-0.07, -0.004), vec2(0.13, -0.006), vec2(-0.13, 0.006),
                    vec2(0.21, 0.008), vec2(-0.21, -0.008), vec2(0.32, 0.0), vec2(-0.32, 0.0), vec2(0.0, 0.03), vec2(0.0, -0.03));
                vec3 total = vec3(0.0);
                float others = 0.0;
                for (int k = 0; k < 12; k++) {
                    ivec2 tap = texel + ivec2(wide[k] * float(screen.x));
                    if (tap.x < 0 || tap.x >= screen.x || tap.y < 0 || tap.y >= screen.y) {
                        continue;
                    }
                    vec4 other = texelFetch(HistorySampler, tap, 0);
                    if (other.a > 0.5 / 255.0) {
                        total += other.rgb;
                        others += 1.0;
                    }
                }
                if (others > 0.0) {
                    vec3 average = total / others;
                    result = mix(result, vec4(average * rememberedWeight, rememberedWeight), REFLECTION_MEMORY_FILL);
                }
            }
            if (keep > 0.0) {
                result = mix(result, vec4(remembered * rememberedWeight, rememberedWeight), keep);
            }
        }
    }
#endif
    fragColor = vec4(result.rgb, reflection_pack(result.a, found >= 0.5));
}
