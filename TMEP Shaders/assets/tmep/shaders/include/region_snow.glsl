#ifndef TMEP_REGION_SNOW_GLSL
#define TMEP_REGION_SNOW_GLSL

// Look GRADE_SNOW: see include/regions.glsl for what each hook is for.
//
// variant 0, the storm (Caradhras, the high Misty Mountains): a bright grey-white storm sky, colour drained toward
//   blue-white, and wind-driven snow blowing through the world in sheets and streaks that gust and thicken with
//   distance, ending in a whiteout. The nearest blocks stay readable.
// variant 1, the still cold (Forodwaith): clear crisp air, a pale blue-white grade, a weak pale sun, no storm.
//
// Preset knobs:
//   wind  (0-1): how hard the snow blows: how much of it is in the air, how much of it is fast gale streaks
//                rather than slow drifting spindrift, and how strongly it gusts. Caradhras 1, Misty Mountains ~0.5.
//   extra (0-1): the whiteout: how hard distance is cut by blown snow and how fully the sky turns storm-white.
//                Caradhras 1, Misty Mountains ~0.2.
//
// The snow is advected by a fixed wind (direction and speed never change, so changing wind strength never makes the
// pattern jump); its noise is periodic so that its scroll wraps seamlessly with look.seconds every 20 minutes.

const vec3 SNOW_LUMA = vec3(0.2126, 0.7152, 0.0722);
// where the wind blows to (world xz): westward, a little south, off the mountains
const vec2 SNOW_WIND = vec2(-0.9191450, 0.3939193);
const float SNOW_CYCLE = 6.2831853 / 1200.0;

/** Value noise whose lattice repeats every `period` cells (whole numbers), so whole-period scrolls wrap seamlessly. */
float snow_noise(vec2 p, vec2 period) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    vec2 i0 = mod(i, period) + 11.0;
    vec2 i1 = mod(i + 1.0, period) + 11.0;
    float a = atmos_hash(i0);
    float b = atmos_hash(vec2(i1.x, i0.y));
    float c = atmos_hash(vec2(i0.x, i1.y));
    float d = atmos_hash(i1);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

/** The storm member's weight: 1 deep in Caradhras, 0 in Forodwaith or outside the look. */
float snow_storm(RegionLook look) {
    return look.amount * (1.0 - clamp(look.variant, 0.0, 1.0));
}

/** The still-cold member's weight. */
float snow_calm(RegionLook look) {
    return look.amount * clamp(look.variant, 0.0, 1.0);
}

/** Display-space brightness of snow-filled air: bright by day, a dim blue-grey at night that keeps the land readable. */
vec3 snow_air(vec3 fogColor, LightState state, vec3 direction) {
    // only the hue of the region fog: its brightness can sag where regions blend at a border
    vec3 hue = fogColor / max(max(fogColor.r, fogColor.g), max(fogColor.b, 0.05)) * 0.93;
    float day = state.sunVisibility;
    float level = mix(0.17, 0.97, day) + state.moonVisibility * 0.05;
    vec3 tint = mix(vec3(0.72, 0.82, 1.0), vec3(1.0), day);
    // the hidden sun brightens the snow around it (forward scattering)
    float toward = pow(max(dot(direction, state.sun), 0.0), 4.0) * day;
    return hue * tint * level * (1.0 + toward * 0.18);
}

vec3 snow_grade(RegionLook look, vec3 color) {
    float luma = dot(color, SNOW_LUMA);
    float variant = clamp(look.variant, 0.0, 1.0);
    // the storm: colour drained toward blue-white, blacks lifted by snow in the air, highlights a touch softened
    float white = mix(0.35, 1.0, clamp(look.extra, 0.0, 1.0));
    vec3 storm = mix(vec3(luma), color, mix(0.6, 0.32, white)) * vec3(0.93, 0.98, 1.06);
    storm += (vec3(0.78, 0.83, 0.9) - storm) * 0.085 * white;
    // the still cold: pale and blue, crisp in the mids and highs (darks left alone so nights stay readable)
    vec3 cold = mix(vec3(luma), color, 0.7) * vec3(0.9, 0.97, 1.08);
    cold += (cold - 0.45) * 0.1 * smoothstep(0.1, 0.4, luma);
    cold = mix(cold, vec3(luma) * vec3(0.96, 1.0, 1.06) * 1.04, smoothstep(0.6, 1.0, luma) * 0.4);
    return max(mix(storm, cold, variant), vec3(0.0));
}

void snow_sky_state(RegionLook look, inout LightState state) {
    float storm = snow_storm(look);
    float calm = snow_calm(look);
    // the storm deck: full overcast in Caradhras, a heavy broken deck over the rest of the mountains. atmosStorm is
    // left alone on purpose: it brings lightning and darkens the deck, and this storm is bright and without flashes.
    state.rain = max(state.rain, storm * mix(0.3, 1.0, clamp(look.extra, 0.0, 1.0)));
    // the far north: a clearer sky, and a weak, pale sun
    state.rain *= 1.0 - 0.5 * calm;
    state.sunColor *= mix(vec3(1.0), vec3(0.76, 0.84, 0.95), calm);
}

vec3 snow_sky(RegionLook look, vec3 background, RegionPixel px, vec3 sun) {
    float storm = snow_storm(look) * mix(0.45, 1.0, clamp(look.extra, 0.0, 1.0));
    float calm = snow_calm(look);
    vec3 direction = px.direction;
    float up = clamp(direction.y, 0.0, 1.0);
    float day = smoothstep(-0.12, 0.1, sun.y);
    vec3 result = background;
    if (storm > 0.001) {
        // a bright grey-white dome, brightest at the horizon, with the sun a diffuse glow somewhere inside it
        float level = mix(0.011, 0.47, day) * mix(1.06, 0.8, smoothstep(0.0, 0.8, up));
        // big billows of blown snow crossing the sky with the wind (periodic scroll)
        vec2 across = direction.xz / max(direction.y + 0.25, 0.12);
        vec2 p = vec2(dot(across, SNOW_WIND), dot(across, vec2(-SNOW_WIND.y, SNOW_WIND.x))) * 1.2;
        float billows = snow_noise(p - vec2(px.seconds * 0.06, 0.0), vec2(72.0)) * 0.65
            + snow_noise(p * 2.0 + 13.0 - vec2(px.seconds * 0.18, 0.0), vec2(72.0)) * 0.35;
        float angle = acos(clamp(dot(direction, sun), -1.0, 1.0));
        float glow = (exp(-angle * 2.2) * 0.3 + exp(-angle * 9.0) * 0.3) * day * smoothstep(-0.05, 0.1, sun.y);
        vec3 tint = mix(vec3(0.62, 0.72, 0.95), vec3(0.85, 0.89, 0.96), day);
        vec3 dome = tint * level * mix(0.86, 1.14, billows) + vec3(1.0, 0.97, 0.92) * level * glow;
        result = mix(result, dome, storm);
    }
    if (calm > 0.001) {
        // by day a pale, thin blue, whitening toward the horizon; the night (and the aurora) is left alone
        float luma = dot(result, SNOW_LUMA);
        vec3 pale = luma * vec3(0.8, 0.93, 1.14);
        pale = mix(pale, vec3(luma) * vec3(0.96, 0.99, 1.04) * 1.08, (1.0 - smoothstep(0.0, 0.3, up)) * 0.6);
        result = mix(result, pale, calm * 0.55 * day);
    }
    return result;
}

vec3 snow_cloud(RegionLook look, vec3 cloudColor, RegionPixel px) {
    float storm = snow_storm(look) * mix(0.45, 1.0, clamp(look.extra, 0.0, 1.0));
    float calm = snow_calm(look);
    float luma = dot(cloudColor, SNOW_LUMA);
    // storm cloud is lit white-grey from within, not the dark underside of a rain deck
    vec3 stormCloud = min(vec3(luma) * 1.25, vec3(1.0)) * vec3(0.94, 0.97, 1.02);
    vec3 coldCloud = vec3(luma) * vec3(0.92, 0.97, 1.06);
    return mix(mix(cloudColor, stormCloud, storm * 0.8), coldCloud, calm * 0.4);
}

void snow_fog(RegionLook look, inout vec3 fogColor, inout float light, RegionPixel px, LightState state) {
    // snow-filled air is bright: the world's rain does not darken it, the hidden sun brightens it around itself
    // (not under a roof or in a cave, where the camera's sky light drops)
    float storm = snow_storm(look) * smoothstep(0.15, 0.6, px.skyExposure);
    fogColor = mix(fogColor, snow_air(fogColor, state, px.direction), storm);
    light = mix(light, 1.0, storm);
    // at night the still cold turns its fog toward blue (the storm's air already does)
    fogColor = mix(fogColor, fogColor * vec3(0.78, 0.87, 1.08), (1.0 - state.sunVisibility) * snow_calm(look));
}

vec3 snow_haze(RegionLook look, vec3 color, RegionPixel px, LightState state, vec3 sun) {
    float storm = snow_storm(look);
    if (storm < 0.005) {
        return color;
    }
    float wind = clamp(look.wind, 0.0, 1.0);
    float extra = clamp(look.extra, 0.0, 1.0);
    // indoors and in caves the camera's sky light drops: no snow blowing in there, and much less whiteout
    float outside = smoothstep(0.15, 0.6, px.skyExposure);
    float drift = storm * wind * outside;
    float whiteout = storm * extra * extra * mix(0.35, 1.0, outside);
    if (drift < 0.005 && whiteout < 0.005) {
        return color;
    }
    float t = px.seconds;
    vec2 side = vec2(-SNOW_WIND.y, SNOW_WIND.x);
    vec3 direction = px.direction;
    float reach = min(px.distance, 600.0);

    // gusts: fronts of thicker snow travelling with the wind (12 blocks/s), and a slow swell and fall in time
    vec3 g = px.origin + direction * 22.0;
    float front = snow_noise(vec2(dot(g.xz, SNOW_WIND) * 0.0125 - t * 0.15, dot(g.xz, side) * 0.015 + g.y * 0.01), vec2(90.0, 256.0));
    float swell = 0.5 + 0.3 * sin(t * SNOW_CYCLE * 37.0) + 0.2 * sin(t * SNOW_CYCLE * 61.0 + 1.3);
    float gust = smoothstep(0.25, 0.85, front * 0.65 + swell * 0.35);
    float strength = mix(1.0, mix(0.55, 1.4, gust), wind);

    vec3 air = snow_air(look.fogColor, state, direction);
    vec3 veilColor = air * 0.93;
    vec3 snowColor = min(air * 1.1 + 0.02, vec3(1.0));

    // the whiteout: blown snow cutting the distance, clear for the first few blocks, surging with the gusts
    float veilRate = 0.035 * whiteout * mix(0.75, 1.3, gust);
    float cap = mix(0.75, 0.97, extra) * storm;
    // over the open sky it thins upward, so the storm dome and its glow still show overhead
    float skyCap = px.surface ? cap : cap * mix(1.0, 0.45, smoothstep(0.0, 0.6, direction.y));
    float veil = min(1.0 - exp(-max(reach - 6.0, 0.0) * veilRate), skyCap);
    color = mix(color, veilColor, veil);

    if (drift < 0.005) {
        return color;
    }
    // blown snow at three distances, back to front: long streaks of gale-driven snow (12 blocks/s) over slower
    // spindrift that drifts (5 blocks/s) and settles (1.2 blocks/s); the stronger the wind, the more of the fast kind
    float fast = mix(0.3, 0.8, wind);
    float threshold = mix(0.62, 0.4, wind);
    const vec3 SHELLS = vec3(34.0, 15.0, 6.0);
    const vec3 OPACITY = vec3(0.5, 0.36, 0.22);
    for (int k = 0; k < 3; k++) {
        float d = SHELLS[k];
        float visible = smoothstep(d - 2.0, d + 1.5, px.distance);
        if (visible <= 0.0) {
            continue;
        }
        vec3 p = px.origin + direction * d;
        float a = dot(p.xz, SNOW_WIND);
        float c = dot(p.xz, side);
        // the gale streaks wander a little across the wind as they go (periodic in time)
        float wander = sin(a * 0.11 + p.y * 0.2 - t * SNOW_CYCLE * 200.0) * 1.6;
        float gale = snow_noise(vec2(a * 0.07 - t * 0.84, (c + wander) * 0.22 + p.y * 0.16), vec2(72.0, 512.0));
        float settle = snow_noise(vec2(a * 0.045 - t * 0.225 + 5.3, p.y * 0.3 + t * 0.36 - c * 0.1), vec2(90.0, 144.0));
        float field = mix(settle, gale, fast);
        float density = smoothstep(threshold, threshold + 0.3, field * strength);
        // each sheet is itself seen through the whiteout in front of it
        vec3 sheet = mix(snowColor, veilColor, min(1.0 - exp(-max(d - 6.0, 0.0) * veilRate), cap));
        color = mix(color, sheet, density * OPACITY[k] * drift * visible);
    }
    return color;
}

#endif
