#version 330
#extension GL_ARB_separate_shader_objects : require

#include <tmep:world.glsl>
#include <tmep:shader_params.glsl>
#include <tmep:lighting.glsl>

uniform sampler2D InSampler;
uniform sampler2D PreviousSampler;

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

float raw(int index) {
    return camera_slot(InSampler, CAMERA_DATA_PARAM_SLOT + index);
}

// How quickly a region's look comes and goes, as a share of the way per 60th of a second: about 5 seconds to most of
// the way. Everything a region drives eases at this one rate, so a look can divide by its amount to get the region's
// own value back. The border fade the server sends (PARAM_REGION_FADE) does the fading in space; this is the fade in time.
const float REGION_RATE = 0.008;

// the game time, kept to 24 bits (about 0.07 ms) in SMOOTH_CLOCK
vec4 clock_encode(float time) {
    float scaled = floor(fract(time) * 16777215.0 + 0.5);
    float high = floor(scaled / 65536.0);
    float mid = floor((scaled - high * 65536.0) / 256.0);
    return vec4(high, mid, scaled - high * 65536.0 - mid * 256.0, 255.0) / 255.0;
}

float clock_decode(vec4 color) {
    vec3 bytes = floor(color.rgb * 255.0 + 0.5);
    return (bytes.r * 65536.0 + bytes.g * 256.0 + bytes.b) / 16777215.0;
}

// seconds of game time since the last frame (0 while paused), at most a quarter second so a hitch or /time set never
// jumps a fade
float frameSeconds = 0.0;

// a rate given per 60th of a second, made into this frame's share: the same fade at 30 fps as at 240
float ease(float rate) {
    return rate >= 1.0 ? 1.0 : 1.0 - pow(1.0 - rate, frameSeconds * 60.0);
}

void main() {
    int index = int(gl_FragCoord.x);
    if (index >= SMOOTH_COUNT) {
        fragColor = vec4(0.0);
        return;
    }
    // both ends quantised the same way, so the frame times add up exactly to the time that passed
    vec4 clockTexel = texelFetch(PreviousSampler, ivec2(SMOOTH_CLOCK, 0), 0);
    float now = clock_decode(clock_encode(GameTime));
    if (clockTexel.a > 0.5) {
        frameSeconds = min(fract(now - clock_decode(clockTexel) + 1.0) * 1200.0, 0.25);
    }
    if (index == SMOOTH_CLOCK) {
        fragColor = clock_encode(GameTime);
        return;
    }
    cameraScreenSize = textureSize(InSampler, 0);
    bool valid = abs(camera_slot(InSampler, CAMERA_DATA_MAGIC_SLOT) - CAMERA_DATA_MAGIC) < 0.25;
    vec4 previousTexel = texelFetch(PreviousSampler, ivec2(index, 0), 0);
    bool hasPrevious = previousTexel.a > 0.5;
    float previous = hasPrevious ? precise_decode(previousTexel) : 0.0;
    if (!valid) {
        fragColor = index == SMOOTH_SURFACED || index == SMOOTH_TRANSPARENCY ? previousTexel : precise_encode(previous);
        return;
    }
    if (index == SMOOTH_TRANSPARENCY) {
        vec3 flag = texelFetch(InSampler, camera_transparency_flag_pixel(cameraScreenSize), 0).rgb;
        if (all(lessThan(abs(flag - CAMERA_TRANSPARENCY_FLAG), vec3(1.5 / 255.0)))) {
            fragColor = vec4(0.0, 0.0, 0.0, 1.0);
        } else if (previousTexel.b > 0.5) {
            fragColor = previousTexel;
        } else {
            fragColor = precise_encode(GameTime);
            fragColor.b = 1.0;
        }
        return;
    }
    if (index == SMOOTH_SURFACED) {
        bool underwater = abs(camera_slot(InSampler, CAMERA_DATA_FOG_START_SLOT) + 8.0) < 0.5 && camera_slot(InSampler, CAMERA_DATA_FOG_END_SLOT) <= 96.5;
        if (underwater) {
            fragColor = precise_encode(GameTime);
            fragColor.b = 1.0;
        } else {
            fragColor = previousTexel;
        }
        return;
    }

    if (index >= SMOOTH_MIST_0 && index <= SMOOTH_MIST_KEY_1) {
        int zone = index >= SMOOTH_MIST_KEY_0 ? index - SMOOTH_MIST_KEY_0 : index - SMOOTH_MIST_0;
        int base = PARAM_MIST_ZONE + zone * MIST_ZONE_SLOTS;
        uint x = uint(round(raw(base) * 65535.0));
        uint z = uint(round(raw(base + 1) * 65535.0));
        float key = float(((x * 40503u) ^ (z * 2654435761u)) >> 16u) / 65535.0;
        if (index >= SMOOTH_MIST_KEY_0) {
            fragColor = precise_encode(key);
            return;
        }
        float storedKey = precise_decode(texelFetch(PreviousSampler, ivec2(SMOOTH_MIST_KEY_0 + zone, 0), 0));
        if (!hasPrevious || abs(key - storedKey) > 0.5 / 65535.0) {
            fragColor = precise_encode(0.0);
            return;
        }
        bool present = raw(base + 5) * 65535.0 >= 255.5 && raw(base + 3) * 65535.0 >= 255.5;
        float target = present ? 1.0 : 0.0;
        float value = previous + (target - previous) * ease(0.02);
        fragColor = precise_encode(abs(target - value) < 0.0005 ? target : value);
        return;
    }

    uint colorBits = uint(round(raw(PARAM_FOG_COLOR) * 65535.0));
    uint flags = uint(round(raw(PARAM_FLAGS) * 65535.0));
    int style = int(round(raw(PARAM_GRADE_STYLE) * 65535.0));
    float power = raw(PARAM_EMITTER_POWER) * 65535.0;
    // the datapack fades a region out toward its border; everything the region does scales with it
    float blend = 1.0 - raw(PARAM_REGION_FADE);
    float rate = 0.02;
    float target = 0.0;

    if (index == SMOOTH_HEAT) {
        target = raw(PARAM_HEAT) * blend;
        rate = REGION_RATE;
    } else if (index == SMOOTH_FOG_R) {
        target = float((colorBits >> 11u) & 31u) / 31.0;
    } else if (index == SMOOTH_FOG_G) {
        target = float((colorBits >> 5u) & 63u) / 63.0;
    } else if (index == SMOOTH_FOG_B) {
        target = float(colorBits & 31u) / 31.0;
    } else if (index == SMOOTH_FOG_DENSITY) {
        target = raw(PARAM_FOG_DENSITY) * blend;
        rate = REGION_RATE;
    } else if (index == SMOOTH_GRADE_STYLE) {
        float current = precise_decode(texelFetch(PreviousSampler, ivec2(SMOOTH_GRADE_AMOUNT, 0), 0));
        float wanted = float(clamp(style, 0, 15)) / 15.0;
        fragColor = precise_encode(current < 0.02 || !hasPrevious ? wanted : previous);
        return;
    } else if (index == SMOOTH_GRADE_AMOUNT) {
        float currentStyle = precise_decode(texelFetch(PreviousSampler, ivec2(SMOOTH_GRADE_STYLE, 0), 0));
        bool sameStyle = abs(currentStyle - float(clamp(style, 0, 15)) / 15.0) < 0.01;
        target = sameStyle ? raw(PARAM_GRADE_AMOUNT) * blend : 0.0;
        // a different look fades the old one out quicker, then the new one comes in at the region rate
        rate = sameStyle ? REGION_RATE : 0.04;
    } else if (index == SMOOTH_WRAITH) {
        target = raw(PARAM_WRAITH) * blend;
        rate = REGION_RATE;
    } else if (index == SMOOTH_GLOOM) {
        target = raw(PARAM_GLOOM) * blend;
        rate = REGION_RATE;
    } else if (index == SMOOTH_ASH) {
        target = (flags & 1u) != 0u ? blend : 0.0;
        rate = REGION_RATE;
    } else if (index == SMOOTH_AURORA) {
        target = (flags & 2u) != 0u ? blend : 0.0;
        rate = 0.005;
    } else if (index == SMOOTH_EERIE) {
        target = (flags & 4u) != 0u ? blend : 0.0;
        rate = 0.008;
    } else if (index == SMOOTH_EMITTER_STRENGTH) {
        target = mod(power, 256.0) / 255.0;
        rate = 0.08;
    } else if (index == SMOOTH_RAIN_SCREEN) {
        float daytime = camera_slot(InSampler, CAMERA_DATA_DAYTIME_SLOT);
        float weather = camera_slot(InSampler, CAMERA_DATA_WEATHER_SLOT);
        if ((flags & 8u) != 0u && blend > 0.5) {
            weather = 1.0;
        }
        float rain = daytime >= 0.0 && weather >= 0.0 && weather <= 1.01 ? light_state(daytime / 24000.0, clamp(weather, 0.0, 1.0)).rain : 0.0;
        float sky = camera_slot(InSampler, CAMERA_DATA_SKY_SLOT);
        target = rain * smoothstep(0.86, 0.97, sky);
        rate = 0.03;
    } else if (index == SMOOTH_VARIANT) {
        target = raw(PARAM_VARIANT);
        // while the look is faded out (between two looks) the variant jumps straight to the new region's
        float amount = precise_decode(texelFetch(PreviousSampler, ivec2(SMOOTH_GRADE_AMOUNT, 0), 0));
        rate = amount < 0.02 ? 1.0 : 0.02;
    } else if (index == SMOOTH_WIND) {
        target = raw(PARAM_WIND) * blend;
        rate = REGION_RATE;
    } else if (index == SMOOTH_EXTRA) {
        target = raw(PARAM_EXTRA) * blend;
        rate = REGION_RATE;
    } else if (index == SMOOTH_CEILING) {
        target = float((flags >> 4u) & 15u) / 15.0 * blend;
        rate = REGION_RATE;
    } else if (index == SMOOTH_VENOM) {
        // the player's own state, not the region's: no border fade. It comes on in a second or two and wears off slowly
        target = float((flags >> 8u) & 15u) / 15.0;
        rate = target > previous ? 0.04 : 0.012;
    } else if (index == SMOOTH_LANDMARK_X || index == SMOOTH_LANDMARK_Z) {
        // a position, not a strength: taken as sent
        target = raw(index == SMOOTH_LANDMARK_X ? PARAM_LANDMARK_X : PARAM_LANDMARK_Z);
        rate = 1.0;
    } else if (index == SMOOTH_EMITTER_RADIUS) {
        target = floor(power / 256.0) / 255.0;
        rate = 1.0;
    }
    float value = hasPrevious ? previous + (target - previous) * ease(rate) : target;
    if (abs(target - value) < 0.0005) {
        value = target;
    }
    fragColor = precise_encode(value);
}
