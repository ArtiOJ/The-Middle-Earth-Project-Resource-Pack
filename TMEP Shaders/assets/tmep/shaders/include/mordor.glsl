#ifndef TMEP_MORDOR_GLSL
#define TMEP_MORDOR_GLSL
#include <tmep:look_settings.glsl>
#include <tmep:atmosphere.glsl>
#include <tmep:shader_params.glsl>

// The land under the Shadow: no blue anywhere, a brown-grey lid of smoke in place of a sky, the sun a dim red disc
// when it shows at all, and the Mountain glowering on the underside of the smoke. Day and night differ little.

const vec3 MORDOR_LUMA = vec3(0.2126, 0.7152, 0.0722);
// the glow is set deep in linear light: the display gamma lifts green and blue a lot, so anything paler turns
// yellow-white on screen
const vec3 MORDOR_GLOW_COLOR = vec3(1.0, 0.16, 0.014);
const vec3 MORDOR_SUN_COLOR = vec3(1.0, 0.24, 0.06);

/** Slow breathing of the Mountain's fire with occasional flares, 0.5 to about 1.6. */
float mordor_pulse(float seconds) {
    float breath = 0.75 + 0.25 * sin(seconds * 0.45) * sin(seconds * 0.173 + 1.3);
    float slot = floor(seconds / 4.0);
    float flare = 0.0;
    for (int k = 0; k < 2; k++) {
        float s = slot - float(k);
        float chance = atmos_hash(vec2(s, 31.7));
        if (chance > 0.72) {
            float age = seconds - s * 4.0;
            flare += (chance - 0.72) * 3.0 * exp(-age * 1.1) * (0.7 + 0.3 * step(0.5, fract(age * 7.0 + chance * 5.0)));
        }
    }
    return breath + flare;
}

/**
 * The glow of Orodruin on the smoke, for a view direction, in linear light: a hot halo around the crater that fades
 * above it (never a column up the sky), and a faint warmth low along the horizon in the Mountain's direction.
 */
vec3 mordor_glow(vec3 origin, vec3 direction, float seconds) {
#ifndef MORDOR_MOUNTAIN_Y
#define MORDOR_MOUNTAIN_Y 300.0
#endif
    vec2 toMountain = params_landmark_or(vec2(MORDOR_MOUNTAIN_X, MORDOR_MOUNTAIN_Z)) - origin.xz;
    float distance = length(toMountain);
    vec2 heading = normalize(direction.xz + vec2(1e-5, 0.0));
    float facing = dot(heading, toMountain / max(distance, 1.0));
    float across = acos(clamp(facing, -1.0, 1.0));
    float near = 1.0 - smoothstep(400.0, 2500.0, distance);
    // the crater's height in the view, and how far above or below it this direction looks
    float crater = atan(MORDOR_MOUNTAIN_Y - origin.y, max(distance, 1.0));
    float above = asin(clamp(direction.y, -1.0, 1.0)) - crater;
    // a halo around the crater, wider close up, falling off faster above it than to the sides, with a tight white-hot
    // heart right over the crater; the fire flickers fast and surges now and then, and the surges carry the whole glow
    float size = mix(0.05, 0.14, near);
    // the fire lights the smoke rising over the crater: the glow climbs above it and stops short below it (below the
    // crater is the Mountain itself)
    float spot = length(vec2(across, max(above, 0.0) * 0.7 + max(-above, 0.0) * 3.0));
    float halo = exp(-spot / size);
    float heart = exp(-spot / (size * 0.28));
    float pulse = mordor_pulse(seconds);
    float flicker = 0.88 + 0.12 * sin(seconds * 9.3) * sin(seconds * 5.7 + 1.4);
    float surge = pulse * pulse;
    // a faint warmth along the horizon toward the Mountain
    float horizon = exp(-across * mix(3.2, 2.2, near)) * exp(-max(direction.y, 0.0) * 7.0) * smoothstep(-0.1, 0.0, direction.y);
    float reach = 1.0 - smoothstep(3500.0, 8000.0, distance);
    vec3 glow = (MORDOR_GLOW_COLOR * (halo * 1.6 * surge + horizon * 0.2 * pulse) + vec3(1.0, 0.42, 0.1) * heart * 1.4 * surge * flicker) * reach;
    // squeeze the brightest parts as a whole, keeping the hue: the core goes deeper red-orange, not white
    return glow / (1.0 + glow.r * 0.45);
}

/**
 * The lid: the sky and whatever overcast was drawn, turned to smoke. skyLinear is the sky colour before tone
 * mapping. wastes moves from the ash plain (black smoke, fires along the horizon) to the eastern wastes (a high
 * dust haze the sun burns through, pale and dry).
 */
vec3 mordor_lid(vec3 skyLinear, vec3 origin, vec3 direction, vec3 sun, float seconds, float amount, float wastes) {
    float daylight = smoothstep(-0.12, 0.1, sun.y);
    float up = clamp(direction.y, 0.0, 1.0);
    // smoke rolling in two scales, with the big billows lit on their undersides
    vec2 across = direction.xz / max(direction.y + 0.16, 0.08);
    float billows = atmos_fbm(across * 0.55 + vec2(seconds * 0.004, seconds * 0.0015), 4);
    float wisps = atmos_fbm(across * 2.1 + vec2(-seconds * 0.006, seconds * 0.003) + 7.3, 3);
    float structure = clamp(billows * 0.7 + wisps * 0.3, 0.0, 1.0);
    float ridges = smoothstep(0.42, 0.7, structure);
    // by day the lid is a mid grey-brown; by night it keeps a dull floor so the land is never lost
    float level = mix(0.05, 0.17, daylight) * mix(1.0, 1.6, wastes);
    vec3 smokeColor = mix(vec3(0.66, 0.54, 0.44), vec3(0.34, 0.3, 0.28), smoothstep(0.0, 0.45, up));
    vec3 dustColor = mix(vec3(0.82, 0.68, 0.48), vec3(0.6, 0.52, 0.42), smoothstep(0.0, 0.5, up));
    vec3 body = mix(smokeColor, dustColor, wastes);
    // dust is a smoother veil than smoke: less structure, more even
    float texture = mix(mix(0.55, 1.35, structure), mix(0.8, 1.15, structure), wastes);
    vec3 lid = body * level * texture;
    // the sun behind the smoke lights a patch of it; through dust it bleaches a wide area pale
    float sunAngle = acos(clamp(dot(direction, sun), -1.0, 1.0));
    float behind = exp(-sunAngle * mix(2.2, 1.4, wastes)) * smoothstep(-0.05, 0.15, sun.y);
    lid += mix(vec3(0.9, 0.5, 0.25), vec3(1.0, 0.8, 0.55), wastes) * level * behind * mix(0.4, 1.2, ridges) * mix(1.0, 1.6, wastes);
    // fires across the plain light the smoke from below all along the horizon; the wastes have none
    float horizon = exp(-up * 5.0) * smoothstep(-0.12, 0.02, direction.y);
    lid += vec3(0.55, 0.22, 0.08) * horizon * mix(0.025, 0.07, 1.0 - daylight * 0.5) * mix(0.6, 1.4, ridges) * (1.0 - wastes);
    // the sun as a dim red disc with a faint halo on the ash plain, a paler and larger glare through the dust
    float disc = (1.0 - smoothstep(radians(2.6), radians(3.3), sunAngle)) * smoothstep(-0.02, 0.06, sun.y);
    float halo = exp(-sunAngle * mix(5.0, 3.0, wastes)) * smoothstep(-0.02, 0.1, sun.y);
    vec3 sunColor = mix(MORDOR_SUN_COLOR, vec3(1.0, 0.62, 0.3), wastes);
    vec3 red = sunColor * (disc * mix(1.6, 2.4, wastes) + halo * mix(0.2, 0.5, wastes)) * mix(0.6, 1.0, structure);
    vec3 glow = mordor_glow(origin, direction, seconds) * mix(0.7, 1.5, ridges) * (1.0 - wastes * 0.5);
    lid = lid * mix(1.0, 0.8, smoothstep(0.0, 0.25, -direction.y));
    return mix(skyLinear, lid + red + glow, amount);
}

/**
 * The Mountain's fire lighting the land around it (display space): the slopes and the plain within some hundreds of
 * blocks turn red-orange, most on faces turned toward the crater, surging with the fire. `point` is the surface,
 * camera-relative, and `normal` its facing.
 */
vec3 mordor_firelight(vec3 color, vec3 origin, vec3 point, vec3 normal, float seconds, float amount) {
    vec2 xz = params_landmark_or(vec2(MORDOR_MOUNTAIN_X, MORDOR_MOUNTAIN_Z));
#ifdef MORDOR_MOUNTAIN_Y
    float craterY = MORDOR_MOUNTAIN_Y;
#else
    float craterY = 300.0;
#endif
    // the fire reaches the land outside by lighting the smoke above the crater, so the light comes from up there;
    // from the crater itself (inside the Mountain, with no shadows) it lit the Mountain's outer face like a lamp
    vec3 crater = vec3(xz.x, craterY + 140.0, xz.y);
    vec3 toCrater = crater - (origin + point);
    float distance = length(toCrater);
    float reach = 1.0 - smoothstep(700.0, 1600.0, distance);
    if (reach <= 0.0) {
        return color;
    }
    if (dot(normal, -point) < 0.0) {
        normal = -normal;
    }
    float facing = max(dot(normal, toCrater / max(distance, 1.0)), 0.0);
    float falloff = 1.0 / (1.0 + (distance / 280.0) * (distance / 280.0));
    float pulse = mordor_pulse(seconds);
    float light = facing * falloff * reach * pulse * pulse * amount;
    return color + (color * 1.8 + vec3(0.025, 0.007, 0.0)) * vec3(1.0, 0.36, 0.09) * light * 1.5;
}

/** Cloud colour after tone mapping, turned to smoke (or dust) and lit from below by the Mountain. */
vec3 mordor_cloud(vec3 cloudColor, vec3 origin, vec3 direction, float seconds, float amount, float wastes) {
    float luma = dot(cloudColor, MORDOR_LUMA);
    vec3 smoke = vec3(luma) * mix(vec3(0.62, 0.5, 0.42) * 1.05, vec3(0.8, 0.68, 0.52) * 1.15, wastes);
    vec3 glow = mordor_glow(origin, direction, seconds) * 1.6;
    // display-space glow on the cloud bases, compressed as a whole so it stays red-orange
    glow = sqrt(glow / (1.0 + glow.r)) * vec3(1.0, 0.82, 0.6) * (1.0 - wastes * 0.5);
    // the cloud is already shaded as smoke and fire-lit from below where it was traced; this only pulls it together
    return mix(cloudColor, smoke + glow * 0.5, amount * 0.4);
}

/**
 * How much a display colour looks like fire or lava: bright, strongly saturated, red through orange to yellow.
 * The Mordor grades drain everything else and leave these burning against it.
 */
float mordor_fire(vec3 color) {
    float hi = max(color.r, max(color.g, color.b));
    float lo = min(color.r, min(color.g, color.b));
    float saturation = (hi - lo) / max(hi, 1e-4);
    float warm = smoothstep(-0.02, 0.06, color.r - color.g) * smoothstep(-0.06, 0.04, color.g - color.b);
    return smoothstep(0.5, 0.75, saturation) * smoothstep(0.5, 0.82, hi) * warm;
}

/** Fire kept and pushed a little: richer, and a touch toward red so lava reads molten rather than yellow. */
vec3 mordor_fire_pop(vec3 color) {
    float luma = dot(color, MORDOR_LUMA);
    return mix(vec3(luma), color, 1.2) * vec3(1.06, 0.9, 0.78);
}

/** Distance haze turned to the same dirty brown, and thickened. */
vec3 mordor_haze(vec3 hazeDisplay, float amount, float wastes) {
    float luma = dot(hazeDisplay, MORDOR_LUMA);
    return mix(hazeDisplay, vec3(luma) * mix(vec3(0.66, 0.55, 0.46), vec3(0.84, 0.72, 0.54), wastes), amount);
}
#endif
