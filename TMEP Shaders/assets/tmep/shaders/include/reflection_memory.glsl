#ifndef TMEP_REFLECTION_MEMORY_GLSL
#define TMEP_REFLECTION_MEMORY_GLSL

#include <minecraft:globals.glsl>

// Water remembers the last reflection it found together with the moment it found it. The moment is stored as a
// position in a repeating 64 second window, so nothing has to be counted up frame by frame and the fade takes
// the same time at any frame rate.
const float REFLECTION_MEMORY_WINDOW = 64.0;
const float REFLECTION_MEMORY_HOLD = 5.0;    // seconds over which a blocked reflection eases from 100% to 80%
const float REFLECTION_MEMORY_FADE = 5.0;    // further seconds over which it goes from 80% to nothing
const float REFLECTION_MEMORY_MISSED = 0.3;  // seconds remembered when the lookup found nothing and nothing was in the way
const float REFLECTION_MEMORY_BLUR = 2.0;    // pixels of blur per second a reflection has been remembered
const float REFLECTION_MEMORY_FILL = 0.8;    // strength of the stand-in where blocked water remembers nothing
const float REFLECTION_MEMORY_TRAVEL = 1.5;  // seconds a memory ages for every block the camera moves

float reflection_memory_now() {
    return fract(GameTime * 1200.0 / REFLECTION_MEMORY_WINDOW);
}

// 0 is kept for "nothing remembered"
float reflection_memory_stamp() {
    return (floor(reflection_memory_now() * 254.0) + 1.0) / 255.0;
}

// seconds since the stamp, or -1 when nothing is remembered
float reflection_memory_age(float stamp) {
    float code = floor(stamp * 255.0 + 0.5);
    if (code < 0.5) {
        return -1.0;
    }
    return fract(reflection_memory_now() - (code - 1.0) / 254.0) * REFLECTION_MEMORY_WINDOW;
}

// Water whose view of its reflection is blocked keeps it for a long time. Water that simply has nothing to
// reflect any more keeps it only long enough to hide a flicker; holding it longer leaves a trail behind
// reflections as they move across the water.
float reflection_memory_strength(float age, bool blocked) {
    if (age < 0.0) {
        return 0.0;
    }
    if (!blocked) {
        return clamp(1.0 - age / REFLECTION_MEMORY_MISSED, 0.0, 1.0);
    }
    if (age < REFLECTION_MEMORY_HOLD) {
        return 1.0 - 0.2 * age / REFLECTION_MEMORY_HOLD;
    }
    return 0.8 * clamp(1.0 - (age - REFLECTION_MEMORY_HOLD) / REFLECTION_MEMORY_FADE, 0.0, 1.0);
}

// A reflection belongs to where the camera stood. Turning does not spoil it, moving does, so every block
// travelled ages the stamp. One step of the stamp is a quarter second, far more than one frame of walking, so the
// steps are handed out by chance: the fraction decides how often a pixel takes one.
float reflection_memory_travel(float stamp, float blocks, vec2 pixel) {
    float code = floor(stamp * 255.0 + 0.5);
    if (code < 0.5) {
        return 0.0;
    }
    float chance = fract(sin(dot(pixel + fract(GameTime * 24000.0) * 61.0, vec2(12.9898, 78.233))) * 43758.5453);
    float steps = floor(blocks * REFLECTION_MEMORY_TRAVEL * 254.0 / REFLECTION_MEMORY_WINDOW + chance);
    return (mod(code - 1.0 - steps, 254.0) + 1.0) / 255.0;
}

// The reflection pass marks, in the lowest bit of its strength, whether the pixel found its reflection this frame.
float reflection_pack(float weight, bool found) {
    return (floor(clamp(weight, 0.0, 1.0) * 127.0 + 0.5) * 2.0 + (found ? 1.0 : 0.0)) / 255.0;
}

float reflection_weight(float packed) {
    return floor(floor(packed * 255.0 + 0.5) * 0.5) / 127.0;
}

bool reflection_found(float packed) {
    return mod(floor(packed * 255.0 + 0.5), 2.0) > 0.5;
}

#endif
