#ifndef TMEP_REGION_MARSH_GLSL
#define TMEP_REGION_MARSH_GLSL

// Look GRADE_MARSH, the Dead Marshes (variant 0; the look has one member). See include/regions.glsl for the hooks.
//
// Grey-green and still. A flat grey lid of overcast in place of a sky. A low pale mist lies on the pools: thick at
// the water, gone a few blocks up, so the far marsh is a sea of mist and the player wades through it. Out in the
// pools, just under the surface, small pale lights (the candles of the dead) slowly kindle and fade, each at its own
// fixed spot in the world. The grade drains the colour, cools it toward grey-green and never lets it go black.
//
// Datapack knobs: amount (everything), extra (the candles' strength, 0 for none), density and fog (a thin murk at
// every height on top of the mist), gloom.

const vec3 MARSH_LUMA = vec3(0.2126, 0.7152, 0.0722);
const float MARSH_TAU = 6.28318531;

// The pools' surface. The marsh is assumed to lie at sea level (water blocks at y 62, their surface just under 63);
// the mist lies on this height and the candles hang just below it.
const float MARSH_WATER_LEVEL = 62.9;
// Scale height of the mist above the water (blocks) and its density at the water (per block).
const float MARSH_MIST_HEIGHT = 2.0;
const float MARSH_MIST_DENSITY = 0.04;
// The candles: one world cell each (at most), a pale greenish white, hanging this far under the surface.
const float MARSH_CANDLE_CELL = 24.0;
const float MARSH_CANDLE_DEPTH = 0.25;
const vec3 MARSH_CANDLE_COLOR = vec3(0.80, 1.0, 0.84);

/** A slow drift on a closed circle, so it does not jump when look.seconds wraps (20 minutes). */
vec2 marsh_drift(float seconds, float radius) {
    float angle = seconds * (MARSH_TAU / 1200.0);
    return vec2(cos(angle), sin(angle)) * radius + vec2(sin(angle * 2.0), cos(angle * 3.0)) * radius * 0.35;
}

/** The mist's own colour (display space, before light), pale grey-green leaning to the region's fog colour. */
vec3 marsh_mist_tint(RegionLook look) {
    return mix(vec3(0.72, 0.79, 0.73), clamp(look.fogColor * 1.5, 0.0, 1.0), 0.3);
}

/** Mean of exp(-h) along a straight segment from height a to height b (in scale heights above the water). */
float marsh_mean_density(float a, float b) {
    a = max(a, 0.0);
    b = max(b, 0.0);
    float span = b - a;
    return abs(span) < 1e-3 ? exp(-0.5 * (a + b)) : (exp(-a) - exp(-b)) / span;
}

vec3 marsh_grade(RegionLook look, vec3 color) {
    float luma = dot(color, MARSH_LUMA);
    // drained, a cold grey-green cast
    vec3 muted = mix(vec3(luma), color, 0.42) * vec3(0.92, 1.0, 0.97);
    // damp air: the highlights pulled in a little, the blacks lifted so the night stays readable
    muted = muted / (1.0 + muted * 0.18) * 1.12;
    return muted * 0.9 + vec3(0.030, 0.040, 0.038);
}

void marsh_sky_state(RegionLook look, inout LightState state) {
    // a still, even overcast: no storm, no aurora
    state.rain = max(state.rain, 0.82 * look.amount);
    atmosStorm = max(atmosStorm, 0.1 * look.amount);
    atmosAuroraForce *= 1.0 - look.amount;
}

vec3 marsh_sky(RegionLook look, vec3 background, RegionPixel px, vec3 sun) {
    float daylight = smoothstep(-0.14, 0.18, sun.y);
    float up = clamp(px.direction.y, 0.0, 1.0);
    // the lid: almost flat, the faintest slow folds, paler toward the horizon where the mist meets it
    vec2 across = px.direction.xz / max(px.direction.y + 0.2, 0.1);
    float folds = atmos_fbm(across * 0.35 + marsh_drift(look.seconds, 3.0), 3);
    float level = mix(0.0045, 0.09, daylight);
    vec3 grey = mix(vec3(0.75, 0.81, 0.77), vec3(0.62, 0.67, 0.66), smoothstep(0.0, 0.6, up));
    vec3 lid = grey * level * mix(0.92, 1.08, folds) * mix(1.12, 0.9, smoothstep(0.0, 0.5, up));
    // the sun is only a lighter patch somewhere in the grey
    float sunAngle = acos(clamp(dot(px.direction, sun), -1.0, 1.0));
    lid += vec3(0.9, 0.92, 0.86) * level * exp(-sunAngle * 1.6) * 0.45 * smoothstep(-0.05, 0.15, sun.y);
    return mix(background, lid, look.amount * 0.85);
}

vec3 marsh_cloud(RegionLook look, vec3 cloudColor, RegionPixel px) {
    float luma = dot(cloudColor, MARSH_LUMA);
    return mix(cloudColor, vec3(luma) * vec3(0.92, 0.98, 0.95) * 0.9, look.amount * 0.85);
}

void marsh_fog(RegionLook look, inout vec3 fogColor, inout float light, RegionPixel px, LightState state) {
    // the thin murk at every height takes the mist's colour, and keeps a faint floor of light at night
    fogColor = mix(fogColor, marsh_mist_tint(look), 0.4 * look.amount);
    light = mix(light, max(light, 0.16), look.amount);
}

/** One candle's glow along the view ray, or 0. cell is a world cell of MARSH_CANDLE_CELL blocks. */
vec3 marsh_candle(RegionLook look, RegionPixel px, vec2 cell, float density, float height, float night) {
    float h = atmos_hash(cell + vec2(17.3, 41.9));
    // sparse, in loose clusters: some stretches of the marsh have several, some none
    float cluster = atmos_hash(floor(cell / 3.0) + vec2(91.7, 3.3));
    if (h > mix(0.12, 0.6, cluster)) {
        return vec3(0.0);
    }
    vec2 spot = vec2(atmos_hash(cell + vec2(7.1, 2.9)), atmos_hash(cell + vec2(13.3, 29.1)));
    float seconds = look.seconds;
    // each candle has its own slow schedule: it kindles over tens of seconds, breathes while lit, then goes out.
    // whole cycles per 20 minutes, so nothing jumps when the clock wraps
    float gateCycles = floor(7.0 + fract(h * 37.1) * 8.0);
    float breathCycles = floor(80.0 + fract(h * 71.9) * 90.0);
    float shimmerCycles = floor(700.0 + fract(h * 13.7) * 260.0);
    float phase = fract(h * 53.3) * MARSH_TAU;
    float gate = smoothstep(0.05, 0.7, sin(seconds * MARSH_TAU * gateCycles / 1200.0 + phase));
    if (gate <= 0.0) {
        return vec3(0.0);
    }
    float breath = 0.6 + 0.4 * sin(seconds * MARSH_TAU * breathCycles / 1200.0 + phase * 2.3);
    float shimmer = 1.0 + 0.07 * sin(seconds * MARSH_TAU * shimmerCycles / 1200.0 + phase * 5.1);
    // fixed in the world, swaying a hand's breadth as if in a slow current
    vec2 sway = vec2(sin(seconds * MARSH_TAU * 3.0 / 1200.0 + phase), cos(seconds * MARSH_TAU * 4.0 / 1200.0 + phase)) * 0.2;
    vec3 candle = vec3((cell.x + 0.2 + 0.6 * spot.x) * MARSH_CANDLE_CELL + sway.x, MARSH_WATER_LEVEL - MARSH_CANDLE_DEPTH, (cell.y + 0.2 + 0.6 * spot.y) * MARSH_CANDLE_CELL + sway.y);

    vec3 toCandle = candle - px.origin;
    float along = dot(toCandle, px.direction);
    if (along < 0.5) {
        return vec3(0.0);
    }
    vec3 off = toCandle - px.direction * along;
    float d2 = dot(off, off);
    // a small hot core, a soft halo, and a wide faint glow in the mist around it; all keep a least size on screen
    float core = max(0.14, along * 0.0035);
    float halo = max(0.9, along * 0.01);
    float wide = max(2.4, along * 0.02);
    if (d2 > wide * wide) {
        return vec3(0.0);
    }
    // hidden by anything standing above the water in front of it (reeds, banks, a raised block); the water's own
    // surface does not hide it, it is meant to shine up through it
    float visible = 1.0;
    if (px.surface) {
        float surfaceHeight = px.origin.y + px.point.y;
        visible = 1.0 - smoothstep(0.3, 1.0, along - px.distance) * smoothstep(MARSH_WATER_LEVEL + 0.2, MARSH_WATER_LEVEL + 0.6, surfaceHeight);
    }
    // the 3x3 cells searched reach 1.2 cells in every direction; fade each part of the glow out before a grazing
    // ray could need a candle further away than that, so no glow is ever cut by a cell edge
    float reach = abs(px.direction.y) * MARSH_CANDLE_CELL * 1.2;
    float coreLight = exp(-d2 / (core * core)) * (0.14 / core) * (1.0 - smoothstep(0.55, 0.85, core / reach));
    float haloFall = max(1.0 - d2 / (halo * halo), 0.0);
    float haloLight = haloFall * haloFall * 0.12 * (1.0 - smoothstep(0.55, 0.85, halo / reach));
    float wideFall = max(1.0 - d2 / (wide * wide), 0.0);
    float wideLight = wideFall * wideFall * 0.06 * (0.4 + 0.6 * density) * (1.0 - smoothstep(0.55, 0.85, wide / reach));
    // seen through the mist between here and there
    float a = (px.origin.y - MARSH_WATER_LEVEL) / height;
    float b = (candle.y - MARSH_WATER_LEVEL) / height;
    float transmit = exp(-density * MARSH_MIST_DENSITY * along * marsh_mean_density(a, b));
    float far = 1.0 - smoothstep(110.0, 150.0, along);
    float strength = gate * breath * shimmer * visible * transmit * far * mix(0.38, 1.0, night);
    return MARSH_CANDLE_COLOR * (coreLight * 0.6 + haloLight + wideLight) * strength;
}

vec3 marsh_haze(RegionLook look, vec3 color, RegionPixel px, LightState state, vec3 sun) {
    float open = smoothstep(0.1, 0.5, px.skyExposure);
    float amount = look.amount * open;
    if (amount < 0.01) {
        return color;
    }
    float span = px.surface ? px.distance : 1500.0;
    vec3 end = px.origin + px.direction * span;

    // where the mist is sampled for its patchiness: where this ray passes through the middle of the layer,
    // held between a few blocks and 80 blocks out
    float middle = MARSH_WATER_LEVEL + 1.2;
    float crossing = abs(px.direction.y) > 1e-4 ? (middle - px.origin.y) / px.direction.y : 1e4;
    float probe = clamp(crossing, min(span, 8.0), min(span, 80.0));
    vec2 ground = px.origin.xz + px.direction.xz * probe;
    float patchiness = atmos_fbm(ground * 0.045 + marsh_drift(look.seconds, 2.3), 3);
    patchiness = smoothstep(0.2, 0.8, patchiness);
    float height = MARSH_MIST_HEIGHT * mix(0.65, 1.45, patchiness);
    float density = mix(0.45, 1.5, patchiness);

    // optical depth of an exponential layer lying on the water, integrated along the ray
    float a = (px.origin.y - MARSH_WATER_LEVEL) / height;
    float b = (end.y - MARSH_WATER_LEVEL) / height;
    float optical = density * MARSH_MIST_DENSITY * span * marsh_mean_density(a, b);
    float mist = min(1.0 - exp(-optical), 0.9) * amount;

    // pale by day; at night a faint glow of its own so the ground and its shapes still read
    float day = state.sunVisibility;
    float night = 1.0 - day;
    float light = mix(0.12, 0.84, day) * (1.0 - state.rain * 0.3) + state.moonVisibility * 0.03;
    vec3 mistColor = marsh_mist_tint(look) * light;
    mistColor += vec3(0.9, 0.92, 0.85) * pow(max(dot(px.direction, sun), 0.0), 6.0) * 0.08 * day;
    color = mix(color, mistColor, mist);

    // the candles, only out on the water below the eye
    float candles = clamp(look.extra, 0.0, 1.0) * open;
    float plane = MARSH_WATER_LEVEL - MARSH_CANDLE_DEPTH;
    if (candles > 0.01 && px.direction.y < -0.004 && px.origin.y > plane) {
        float toPlane = (plane - px.origin.y) / px.direction.y;
        vec2 hit = px.origin.xz + px.direction.xz * toPlane;
        vec2 base = floor(hit / MARSH_CANDLE_CELL);
        vec3 glow = vec3(0.0);
        for (int i = 0; i < 9; i++) {
            vec2 cell = base + vec2(float(i % 3) - 1.0, float(i / 3) - 1.0);
            glow += marsh_candle(look, px, cell, density, height, night);
        }
        color += glow * candles;
    }
    return color;
}

#endif
