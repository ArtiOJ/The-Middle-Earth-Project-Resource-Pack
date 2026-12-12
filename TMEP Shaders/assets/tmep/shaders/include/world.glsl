#ifndef TMEP_WORLD_GLSL
#define TMEP_WORLD_GLSL

#include <minecraft:globals.glsl>
#include <tmep:camera_data.glsl>

struct Camera {
    mat4 view;
    mat4 projection;
    mat4 inverseView;
    mat4 inverseProjection;
    float daytime;
    float fogStart;
    float fogEnd;
    vec3 fogColor;
    bool underwater;
    float weather;
    bool skyValid;
    bool firstPerson;
    bool valid;
};

ivec2 cameraScreenSize = ivec2(1);

float camera_slot(sampler2D scene, int slot) {
    return camera_data_decode(texelFetch(scene, camera_data_slot_pixel(slot, textureSize(scene, 0)), 0).rgb);
}

mat4 camera_matrix(sampler2D scene, int base) {
    mat4 m;
    for (int c = 0; c < 4; c++) {
        for (int r = 0; r < 4; r++) {
            m[c][r] = camera_slot(scene, base + c * 4 + r);
        }
    }
    return m;
}

Camera camera_load_lite_direct(sampler2D scene) {
    Camera camera;
    cameraScreenSize = textureSize(scene, 0);
    camera.valid = abs(camera_slot(scene, CAMERA_DATA_MAGIC_SLOT) - CAMERA_DATA_MAGIC) < 0.25;
    camera.view = camera_matrix(scene, 0);
    camera.projection = camera_matrix(scene, 16);
    camera.inverseView = mat4(1.0);
    camera.inverseProjection = mat4(1.0);
    camera.daytime = camera_slot(scene, CAMERA_DATA_DAYTIME_SLOT);
    camera.fogStart = camera_slot(scene, CAMERA_DATA_FOG_START_SLOT);
    camera.fogEnd = camera_slot(scene, CAMERA_DATA_FOG_END_SLOT);
    camera.fogColor = vec3(camera_slot(scene, CAMERA_DATA_FOG_COLOR_SLOT), camera_slot(scene, CAMERA_DATA_FOG_COLOR_SLOT + 1), camera_slot(scene, CAMERA_DATA_FOG_COLOR_SLOT + 2));
    camera.underwater = abs(camera.fogStart + 8.0) < 0.5 && camera.fogEnd <= 96.5;
    camera.weather = camera_slot(scene, CAMERA_DATA_WEATHER_SLOT);
    // a region can declare itself arid (flag bit 3): the world's rain then never reaches it, on screen or in the sky
    uint regionFlags = uint(round(camera_slot(scene, CAMERA_DATA_PARAM_SLOT + 7) * 65535.0));
    // (only once the region has more than half taken over; near its border the world's weather still holds)
    bool aridHere = (regionFlags & 8u) != 0u && camera_slot(scene, CAMERA_DATA_PARAM_SLOT + 12) < 0.5;
    if (aridHere && camera.weather >= 0.0 && camera.weather <= 1.01) {
        camera.weather = 1.0;
    }
    camera.firstPerson = camera_slot(scene, CAMERA_DATA_MARKER_DISTANCE_SLOT) < 1.5;
    camera.skyValid = camera.weather >= 0.0 && camera.weather <= 1.01 && camera.daytime >= 0.0 && camera.daytime < 24000.0;
    // inside lava, powder snow or blindness the game's fog ends within a few blocks and hides the sky: the sky and
    // everything drawn from it stand down, or they showed a clear sky straight through the lava
    if (camera.fogEnd > 0.0 && camera.fogEnd < 12.0) {
        camera.skyValid = false;
    }
    return camera;
}

Camera camera_load_direct(sampler2D scene) {
    Camera camera = camera_load_lite_direct(scene);
    mat3 rotation = inverse(mat3(camera.view));
    camera.inverseView = mat4(rotation);
    camera.inverseView[3] = vec4(-(rotation * camera.view[3].xyz), 1.0);
    camera.inverseProjection = inverse(camera.projection);
    return camera;
}
#ifdef CAMERA_FROM_QUAD
layout(location = 1) flat in vec4 quadCamera[19];

Camera camera_quad() {
    Camera camera;
    camera.view = mat4(quadCamera[0], quadCamera[1], quadCamera[2], quadCamera[3]);
    camera.projection = mat4(quadCamera[4], quadCamera[5], quadCamera[6], quadCamera[7]);
    camera.inverseView = mat4(quadCamera[8], quadCamera[9], quadCamera[10], quadCamera[11]);
    camera.inverseProjection = mat4(quadCamera[12], quadCamera[13], quadCamera[14], quadCamera[15]);
    camera.daytime = quadCamera[16].x;
    camera.fogStart = quadCamera[16].y;
    camera.fogEnd = quadCamera[16].z;
    camera.weather = quadCamera[16].w;
    camera.fogColor = quadCamera[17].xyz;
    camera.firstPerson = quadCamera[17].w < 1.5;
    camera.valid = quadCamera[18].x > 0.5;
    cameraScreenSize = ivec2(quadCamera[18].yz + 0.5);
    camera.underwater = abs(camera.fogStart + 8.0) < 0.5 && camera.fogEnd <= 96.5;
    camera.skyValid = camera.weather >= 0.0 && camera.weather <= 1.01 && camera.daytime >= 0.0 && camera.daytime < 24000.0;
    // inside lava, powder snow or blindness the game's fog ends within a few blocks and hides the sky: the sky and
    // everything drawn from it stand down, or they showed a clear sky straight through the lava
    if (camera.fogEnd > 0.0 && camera.fogEnd < 12.0) {
        camera.skyValid = false;
    }
    return camera;
}

Camera camera_load_lite(sampler2D scene) {
    Camera camera = camera_quad();
    return camera.valid ? camera : camera_load_lite_direct(scene);
}

Camera camera_load(sampler2D scene) {
    Camera camera = camera_quad();
    return camera.valid ? camera : camera_load_direct(scene);
}
#else
Camera camera_load_lite(sampler2D scene) {
    return camera_load_lite_direct(scene);
}

Camera camera_load(sampler2D scene) {
    return camera_load_direct(scene);
}
#endif

bool camera_quick_underwater(sampler2D scene) {
    cameraScreenSize = textureSize(scene, 0);
    return abs(camera_slot(scene, CAMERA_DATA_MAGIC_SLOT) - CAMERA_DATA_MAGIC) < 0.25
        && abs(camera_slot(scene, CAMERA_DATA_FOG_START_SLOT) + 8.0) < 0.5
        && camera_slot(scene, CAMERA_DATA_FOG_END_SLOT) <= 96.5;
}

// How open to the sky the camera position is, from its sky light: 0 deep underground, 1 in the open.
// Used where a pass cannot see whether the sun is blocked.
float camera_sky_exposure(sampler2D scene) {
    return smoothstep(0.2, 0.75, camera_slot(scene, CAMERA_DATA_SKY_SLOT));
}

bool camera_has_daytime(Camera camera) {
    return camera.daytime >= 0.0 && camera.daytime < 24000.0;
}

vec3 camera_sun_direction(Camera camera) {
    float timeOfDay = fract(camera.daytime / 24000.0 - 0.25);
    float smoothed = 0.5 - cos(timeOfDay * 3.14159265) * 0.5;
    float celestial = (timeOfDay * 2.0 + smoothed) / 3.0;
    float angle = celestial * 6.2831853;
    const float tilt = 0.6981317;
    return normalize(vec3(-sin(angle), cos(angle) * cos(tilt), cos(angle) * sin(tilt)));
}

vec3 camera_vanilla_sun_direction(Camera camera) {
    float timeOfDay = fract(camera.daytime / 24000.0 - 0.25);
    float smoothed = 0.5 - cos(timeOfDay * 3.14159265) * 0.5;
    float angle = (timeOfDay * 2.0 + smoothed) / 3.0 * 6.2831853;
    return vec3(-sin(angle), cos(angle), 0.0);
}

bool camera_in_celestial_quad(vec3 direction, vec3 axis, float halfSize) {
    if (axis.y < -0.05 || direction.y < -0.02) {
        return false;
    }
    float along = dot(direction, axis);
    if (along <= 0.0) {
        return false;
    }
    vec3 tangent = normalize(cross(vec3(0.0, 0.0, 1.0), axis));
    return abs(direction.z / along) <= halfSize && abs(dot(direction, tangent) / along) <= halfSize;
}

bool camera_sky_stamped(vec3 color) {
    return all(equal(uvec3(color * 255.0 + 0.5) & uvec3(7u), uvec3(5u, 2u, 6u)));
}

vec3 camera_sky_debug(Camera camera, sampler2D scene, ivec2 pixel) {
    vec4 raw = texelFetch(scene, pixel, 0);
    return vec3(raw.a > 0.5 / 255.0 ? 1.0 : 0.0, camera_sky_stamped(raw.rgb) ? 1.0 : 0.0, all(lessThan(abs(raw.rgb - camera.fogColor), vec3(6.0 / 255.0))) ? 1.0 : 0.0);
}

/**
 * Whether a colour is the fog colour: terrain lost in the fog takes it exactly, so it reads as sky. A near-black fog
 * (night, or a dark region) would match any dark terrain too and speckle distant land with sky, so then never.
 */
bool camera_fog_match(Camera camera, vec3 color) {
    return dot(camera.fogColor, vec3(0.2126, 0.7152, 0.0722)) > 0.05 && all(lessThan(abs(color - camera.fogColor), vec3(6.0 / 255.0)));
}

/**
 * A small thing with no depth in front of open sky (a particle): plain sky a few pixels away on all four sides.
 * `depthOf` returns 0 for sky; pass a scene with the sky stamp (minecraft:main or lit).
 */
bool camera_particle_over_sky(Camera camera, sampler2D scene, sampler2D depthTex, ivec2 pixel, ivec2 screen) {
    const ivec2 around[4] = ivec2[](ivec2(4, 0), ivec2(-4, 0), ivec2(0, 4), ivec2(0, -4));
    for (int i = 0; i < 4; i++) {
        ivec2 p = clamp(pixel + around[i], ivec2(0), screen - 1);
        vec4 near = texelFetch(scene, p, 0);
        if (texelFetch(depthTex, p, 0).r > 0.0 || !(near.a > 0.5 / 255.0 || camera_sky_stamped(near.rgb) || camera_fog_match(camera, near.rgb))) {
            return false;
        }
    }
    return true;
}

bool camera_open_sky(Camera camera, vec3 direction, float depth, sampler2D scene, ivec2 pixel) {
    if (depth > 0.0) {
        return false;
    }
    vec4 raw = texelFetch(scene, pixel, 0);
    if (raw.a > 0.5 / 255.0) {
        return true;
    }
    if (camera_fog_match(camera, raw.rgb)) {
        // only next to the real (stamped) sky: far terrain from Distant Horizons is fogged to nearly the fog colour
        // too, in whole patches, and at sunrise and sunset (when the fog colour swings with the sun) those patches
        // flipped to sky and back, so the land vanished or went full of holes
        int agree = 0;
        const ivec2 near[4] = ivec2[](ivec2(2, 0), ivec2(-2, 0), ivec2(0, 2), ivec2(0, -2));
        for (int i = 0; i < 4; i++) {
            vec4 around = texelFetch(scene, pixel + near[i], 0);
            agree += int(camera_sky_stamped(around.rgb) || around.a > 0.5 / 255.0);
        }
        if (agree >= 2) {
            return true;
        }
    }
    bool right = camera_sky_stamped(texelFetch(scene, pixel + ivec2(1, 0), 0).rgb);
    bool left = camera_sky_stamped(texelFetch(scene, pixel - ivec2(1, 0), 0).rgb);
    bool up = camera_sky_stamped(texelFetch(scene, pixel + ivec2(0, 1), 0).rgb);
    bool down = camera_sky_stamped(texelFetch(scene, pixel - ivec2(0, 1), 0).rgb);
    if (camera_sky_stamped(raw.rgb) && (right || left) && (up || down)) {
        return true;
    }
    // a thin thing in front of the sky has sky on both opposite sides; any two sides would also take the edge of a
    // mountain's skyline (sky above and to one side), which nibbled at the peaks
    if ((right && left) || (up && down)) {
        return true;
    }
    const ivec2 wide[8] = ivec2[](ivec2(3, 0), ivec2(-3, 0), ivec2(0, 3), ivec2(0, -3), ivec2(3, 3), ivec2(-3, 3), ivec2(3, -3), ivec2(-3, -3));
    int around = 0;
    for (int i = 0; i < 8; i++) {
        around += int(camera_sky_stamped(texelFetch(scene, pixel + wide[i], 0).rgb));
    }
    if (around >= 6) {
        return true;
    }
    bool above = false;
    bool below = false;
    for (int step = 2; step <= 6; step += 2) {
        above = above || camera_sky_stamped(texelFetch(scene, pixel + ivec2(0, step), 0).rgb);
        // only the real sky below counts: fog-coloured land under a peak (far terrain at sunrise and sunset) made the
        // top few pixels of every mountain read as sky
        below = below || camera_sky_stamped(texelFetch(scene, pixel - ivec2(0, step), 0).rgb);
    }
    if (above && below) {
        return true;
    }
    return false;
}

bool camera_is_data_pixel(ivec2 pixel) {
    return camera_data_in_strip(pixel, cameraScreenSize);
}

vec3 camera_scene_color(sampler2D scene, ivec2 pixel) {
    ivec2 size = textureSize(scene, 0);
    if (camera_data_in_strip(pixel, size)) {
        pixel.y = int(CAMERA_STRIP_HEIGHT * float(size.y)) + 2;
    }
    return texelFetch(scene, pixel, 0).rgb;
}

float camera_clip_depth(float depth) {
    #ifndef RENDERPEARL_DEPTH_IS_ZERO_TO_ONE
    depth = depth * 2.0 - 1.0;
    #endif
    return depth;
}

vec3 camera_relative(Camera camera, vec2 uv, float depth) {
    vec4 view = camera.inverseProjection * vec4(uv * 2.0 - 1.0, camera_clip_depth(depth), 1.0);
    view /= view.w;
    return (camera.inverseView * vec4(view.xyz, 1.0)).xyz;
}

vec3 camera_ray(Camera camera, vec2 uv) {
    vec4 far = camera.inverseProjection * vec4(uv * 2.0 - 1.0, camera_clip_depth(1e-5), 1.0);
    vec4 eye = camera.inverseProjection * vec4(0.0, 0.0, 1.0, 0.0);
    vec3 origin = abs(eye.w) > 1e-6 ? eye.xyz / eye.w : vec3(0.0);
    return normalize((camera.inverseView * vec4(far.xyz / far.w - origin, 0.0)).xyz);
}

vec3 camera_world_origin() {
    return vec3(CameraBlockPos) - CameraOffset;
}

#endif
