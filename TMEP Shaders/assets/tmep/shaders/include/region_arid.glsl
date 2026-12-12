#ifndef TMEP_REGION_ARID_GLSL
#define TMEP_REGION_ARID_GLSL

// Look GRADE_ARID: the dry lands. See include/regions.glsl for what each hook is for.
//
//   variant 0, Harad and the deserts: sun-blasted and bleached, a pale hot sky whitening to a glare at the
//       horizon, dust lying low over the land in the distance. The vanilla deserts use it at a light amount.
//   variant 1, the Desolation of Smaug: burnt grey-black ash flats with a faint brown-orange cast under a dull
//       dusty sky, the sun a warm smudge. A mild cousin of Mordor, without its lid of smoke.
//
// Knobs in the preset: fog:[r,g,b] is the colour of the dust (density stays 0: the dust is drawn by arid_haze,
// thick low down and thin aloft, not by the flat region fog); wind thickens and stirs the dust; heat is the screen
// shimmer (grade.fsh); flag 8 keeps the world's rain away, and arid_sky_state clears its storm sky.

const vec3 ARID_LUMA = vec3(0.2126, 0.7152, 0.0722);
// the dust is thickest at and below the ground (taken as just under the camera, between sea level and a high
// plateau, since the hooks do not know the terrain), and thins by e every ARID_DUST_HEIGHT blocks above it
const vec2 ARID_GROUND = vec2(63.0, 130.0);
const float ARID_DUST_HEIGHT = 38.0;
// dust per block at the ground, Harad (variant 0) and the Desolation (variant 1), at look.amount 1 and no wind
const float ARID_DUST_HARAD = 0.0015;
const float ARID_DUST_DESOLATION = 0.0021;

/** How far the world's weather is held off: already full at a desert's light amount, fading only at the border. */
float arid_dry(RegionLook look) {
    return clamp(look.amount * 2.5, 0.0, 1.0);
}

/** Drift of the dust in noise space: ~3 blocks a second, the wind turning once around in the 20 minute wrap. */
vec2 arid_drift(float seconds) {
    float phase = seconds * (6.2831853 / 1200.0);
    return vec2(cos(phase), sin(phase)) * 7.0;
}

vec3 arid_grade(RegionLook look, vec3 color) {
    float v = clamp(look.variant, 0.0, 1.0);
    vec3 c = max(color, vec3(0.0));
    float luma = dot(c, ARID_LUMA);
    // Harad: colour drains out of the highlights toward a warm white, the mids brighten (white stays white), and
    // the dust in the air lifts the shadows a touch
    vec3 harad = mix(vec3(luma), c, mix(0.84, 0.55, smoothstep(0.35, 0.95, luma))) * vec3(1.05, 1.0, 0.89);
    harad = harad * (1.16 - 0.16 * harad);
    harad += (1.0 - harad) * vec3(0.035, 0.03, 0.02);
    // the Desolation: burnt and dead, colour nearly gone, a faint brown-orange in it, slightly sunk mids, never black
    vec3 ash = mix(vec3(luma), c, 0.36) * vec3(1.05, 0.96, 0.86);
    ash = ash * (0.9 + 0.1 * ash);
    ash += vec3(0.034, 0.025, 0.016) * (1.0 - min(luma, 1.0));
    return max(mix(harad, ash, v), vec3(0.0));
}

void arid_sky_state(RegionLook look, inout LightState state) {
    // no storm sky over the dry lands: the overcast, the storm and its flashes stay away
    float dry = arid_dry(look);
    state.rain *= 1.0 - dry;
    atmosStorm *= 1.0 - dry;
    atmosFlash *= 1.0 - dry;
}

vec3 arid_sky(RegionLook look, vec3 background, RegionPixel px, vec3 sun) {
    float v = clamp(look.variant, 0.0, 1.0);
    vec3 dir = px.direction;
    float up = clamp(dir.y, 0.0, 1.0);
    float low = pow(1.0 - up, 3.0);
    float day = smoothstep(-0.1, 0.2, sun.y);
    float sunUp = smoothstep(-0.05, 0.1, sun.y);
    float angle = acos(clamp(dot(dir, sun), -1.0, 1.0));
    float luma = dot(background, ARID_LUMA);

    // Harad: the blue washed thin and pale, whitening to a hot glare toward the horizon; the sun's glare spread wide;
    // at dusk a dusty warmth along the horizon
    vec3 harad = mix(background, vec3(luma) * vec3(0.9, 0.97, 1.06), 0.35 * day);
    harad = mix(harad, vec3(luma * 1.25) * vec3(1.0, 0.95, 0.86), low * 0.85 * day);
    harad = mix(harad, vec3(luma) * vec3(1.15, 0.9, 0.66), low * (1.0 - day) * 0.3);
    harad += vec3(1.0, 0.88, 0.7) * exp(-angle * 2.6) * 0.22 * sunUp;

    vec3 desolation = background;
    if (v > 0.005) {
        // a dull dust sky, greyer overhead and browner low down, with slow broad veils drifting through it
        vec2 across = dir.xz / max(dir.y + 0.18, 0.08);
        float veil = atmos_fbm(across * 0.8 + arid_drift(px.seconds) * 0.15, 3);
        vec3 dust = vec3(luma) * mix(vec3(0.94, 0.87, 0.78), vec3(1.08, 0.86, 0.64), low) * mix(0.78, 0.92, low);
        dust *= mix(0.86, 1.14, smoothstep(0.2, 0.7, veil));
        desolation = mix(background, dust, mix(0.72, 0.95, low));
        // the sun a warm smudge in the dust
        desolation += vec3(1.0, 0.68, 0.4) * exp(-angle * 3.5) * 0.1 * sunUp;
    }
    return mix(background, mix(harad, desolation, v), look.amount);
}

vec3 arid_cloud(RegionLook look, vec3 cloudColor, RegionPixel px) {
    float v = clamp(look.variant, 0.0, 1.0);
    float luma = dot(cloudColor, ARID_LUMA);
    // bleached thin clouds over Harad; dust-grey ones over the Desolation
    vec3 harad = mix(cloudColor, vec3(luma) * vec3(1.04, 1.0, 0.92), 0.5);
    vec3 desolation = vec3(luma) * vec3(0.95, 0.86, 0.76) * 0.92;
    return mix(cloudColor, mix(harad, desolation, v), look.amount);
}

void arid_fog(RegionLook look, inout vec3 fogColor, inout float light, RegionPixel px, LightState state) {
    // only seen if a preset gives the region a fog density: let it be dust, lit warm toward the sun
    float toward = pow(max(dot(px.direction, state.sun), 0.0), 5.0) * state.sunVisibility;
    light *= 1.0 + toward * 0.4 * (1.0 - 0.5 * clamp(look.variant, 0.0, 1.0)) * look.amount;
}

vec3 arid_haze(RegionLook look, vec3 color, RegionPixel px, LightState state, vec3 sun) {
    float open = smoothstep(0.25, 0.85, px.skyExposure) * look.amount;
    if (open < 0.01) {
        return color;
    }
    float v = clamp(look.variant, 0.0, 1.0);
    vec3 dir = px.direction;
    float reach = px.surface ? min(px.distance, 2500.0) : 3000.0;
    // dust in a layer over the ground: the optical depth along the ray through exp(-(height - ground) / H)
    float ground = clamp(px.origin.y - 3.0, ARID_GROUND.x, ARID_GROUND.y);
    float base = exp(-clamp((px.origin.y - ground) / ARID_DUST_HEIGHT, -1.0, 8.0));
    float x = clamp(dir.y * reach / ARID_DUST_HEIGHT, -3.0, 60.0);
    float path = reach * (abs(x) > 1e-3 ? (1.0 - exp(-x)) / x : 1.0);
    float depth = base * path * mix(ARID_DUST_HARAD, ARID_DUST_DESOLATION, v) * (1.0 + 0.7 * look.wind);
    // drifting thicker and thinner patches, fixed in the world (sampled on the ray, at most 120 blocks out)
    vec3 q = px.origin + dir * min(reach, 120.0);
    float patches = atmos_fbm(vec2(q.x + q.y * 0.6, q.z) * 0.011 + arid_drift(px.seconds), 2);
    depth *= mix(0.5, 1.5, smoothstep(0.12, 0.62, patches));
    float amount = min(1.0 - exp(-depth), px.surface ? 0.7 : 0.5) * open;

    // the dust is the preset's fog colour, lit by the sun (bright and warm toward it), dim and faint at night
    vec3 tint = state.sunColor / max(max(state.sunColor.r, state.sunColor.g), max(state.sunColor.b, 1e-3));
    float facing = max(dot(dir, sun), 0.0);
    float light = mix(0.06, mix(1.0, 0.74, v), state.sunVisibility) + state.moonVisibility * 0.04;
    vec3 dust = look.fogColor * (light + tint * pow(facing, 5.0) * 0.45 * state.sunVisibility * (1.0 - 0.5 * v));
    return mix(color, dust, amount);
}

#endif
