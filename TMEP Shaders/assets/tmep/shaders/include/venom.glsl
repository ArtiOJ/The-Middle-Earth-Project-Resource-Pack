#ifndef TMEP_VENOM_GLSL
#define TMEP_VENOM_GLSL

// Venom: what a spider's bite does to the one it bit (Shelob's, the spiderlings of Mirkwood). Not a region's look: the
// server sends it for the player (flags bits 8-11, SMOOTH_VENOM, 0 to 1), wherever they stand. Two halves, so each
// tier pays only for what it can:
//   venom_murk   regions pass (Medium and up): the world sinks into a sick yellow-green murk with distance, so sight
//                shortens in the world itself and not on the lens. Breathes slowly.
//   venom_grade  grade pass (every tier with shaders): the colours drain and turn bilious, the picture smears and
//                sways a little, as if seen through a fever.
// Nothing here is a screen overlay (no vignette, no veins, no specks) and nothing is faster than a slow breath, so it
// cannot strobe. It never hides what is close: the murk is a function of distance, so a fight stays readable.

const vec3 VENOM_LUMA = vec3(0.2126, 0.7152, 0.0722);
// whole turns per 20 minutes, so the animation stays continuous when GameTime wraps (360 turns: a 3.3 second breath)
const float VENOM_BREATH = 6.2831853 / 1200.0 * 360.0;
const float VENOM_SWAY = 6.2831853 / 1200.0 * 150.0;

/** A slow, uneven breath, 0 to 1. */
float venom_pulse(float seconds) {
    return 0.5 + 0.32 * sin(seconds * VENOM_BREATH) + 0.18 * sin(seconds * VENOM_BREATH * 0.61 + 1.3);
}

/** Display-space colour of a pixel `dist` blocks away, seen by someone venom-sick by `amount` (0 to 1). */
vec3 venom_murk(vec3 color, float amount, float dist, float seconds) {
    float density = amount * mix(0.026, 0.04, venom_pulse(seconds));
    float murk = (1.0 - exp(-dist * density)) * 0.8;
    vec3 murkColor = vec3(0.075, 0.1, 0.045) + vec3(0.03, 0.0, 0.035) * (1.0 - amount);
    return mix(color, murkColor, murk);
}

/** The colours of the whole picture, display space; smearA and smearB are the picture slipped by venom_offset. */
vec3 venom_grade(vec3 color, float amount, float seconds, vec3 smearA, vec3 smearB) {
    float pulse = venom_pulse(seconds);
    // the smear: two copies of the picture slipping apart and back, blended in
    color = mix(color, (color + smearA + smearB) / 3.0, amount * 0.55);
    float luma = dot(color, VENOM_LUMA);
    // drained, then bilious: greens up, reds and blues down, deeper in the shadows
    vec3 sick = mix(vec3(luma), color, 0.5) * vec3(0.84, 1.04, 0.66);
    sick += vec3(0.012, 0.016, 0.006) * (1.0 - smoothstep(0.0, 0.35, luma));
    color = mix(color, sick, amount * (0.7 + 0.2 * pulse));
    // a little dimmer when the breath is in
    return color * (1.0 - 0.14 * amount * pulse);
}

/** The uv offsets of the two smeared copies: slow circles, wider as the venom deepens. */
vec2 venom_offset(float amount, float seconds, float phase) {
    float a = seconds * VENOM_SWAY + phase;
    return vec2(sin(a), cos(a * 0.8 + 0.5)) * 0.0055 * amount * (0.6 + 0.4 * venom_pulse(seconds));
}

#endif
