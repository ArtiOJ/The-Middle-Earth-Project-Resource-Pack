#ifndef TMEP_REGION_CORPSE_GLSL
#define TMEP_REGION_CORPSE_GLSL

// Look GRADE_CORPSE, "corpse-light": the pale dead light of the Enemy's servants. Not fire: cold and green-white.
// See include/regions.glsl for what each hook is for.
//
//   variant 0, Minas Morgul and the Morgul Vale: the world drained cold, highlights a sickly green-white. A pale
//     mist lies on the valley floor and glows by itself, so the vale is a little lighter at night than it should be;
//     faint luminous flowers breathe in the grass; the sky is dim, and green and glowing low down, most of all over
//     the tower once MORGUL_TOWER_X/Z are known (with a faint column of light rising from it). While the tower is
//     unknown (or far away) the glow comes evenly from the whole valley floor.
//   variant 1, the Paths of the Dead: dim and cold green-blue, with a ghostly mist that drifts steadily along the
//     ground like a host on the march. Mostly underground, so the grade and the fog carry it.
//
// look.extra is the strength of the corpse-light (the glowing mist, the flowers, the tower's glow, the lifted darks):
// 0.8 in Minas Morgul, 0.4 in the Paths. look.wind is unused.

const float MORGUL_TOWER_X = 0.0;
const float MORGUL_TOWER_Z = 0.0;
// the faint column of corpse-light over the tower (0 turns it off); only drawn while the tower is within ~4000 blocks
const float MORGUL_TOWER_BEAM = 1.0;

const vec3 CORPSE_LUMA = vec3(0.2126, 0.7152, 0.0722);
// the corpse-light of Morgul, a pale sickly green-white
const vec3 CORPSE_MORGUL_LIGHT = vec3(0.58, 1.0, 0.66);
// the light of the Dead, cold green-blue
const vec3 CORPSE_DEAD_LIGHT = vec3(0.44, 0.84, 0.96);
// one cycle per 20 minutes: every animation runs at a whole multiple of it, so nothing jumps when time wraps
const float CORPSE_TAU = 6.2831853 / 1200.0;

/** The corpse-light's strength from look.extra (which is faded with amount, like everything else), about 0 to 1.25. */
float corpse_strength(RegionLook look) {
    return clamp(look.extra / max(look.amount, 0.02), 0.0, 1.0) * 1.25;
}

vec3 corpse_light(float variant) {
    return mix(CORPSE_MORGUL_LIGHT, CORPSE_DEAD_LIGHT, variant);
}

/** A slow, faint breathing of the light, 0.85 to 1.15, periodic in the 20-minute wrap. */
float corpse_breath(float seconds) {
    return 1.0 + 0.15 * sin(seconds * CORPSE_TAU * 37.0) * sin(seconds * CORPSE_TAU * 14.0 + 1.1);
}

/**
 * How much the view looks toward the tower, from about 0.35 (away) to 1.3 (straight at it), or 0.75 everywhere
 * while the tower is unknown or far off (the glow then rises evenly from the whole vale). Right at the tower the
 * glow is all around.
 */
float corpse_tower_spread(vec3 origin, vec3 direction) {
    vec2 toTower = params_landmark_or(vec2(MORGUL_TOWER_X, MORGUL_TOWER_Z)) - origin.xz;
    float distance = length(toTower);
    float known = 1.0 - smoothstep(2500.0, 5000.0, distance);
    vec2 heading = normalize(direction.xz + vec2(1e-5, 0.0));
    float facing = dot(heading, toTower / max(distance, 1.0));
    float angle = acos(clamp(facing, -1.0, 1.0));
    float toward = exp(-angle * 1.4) * 0.65 + exp(-angle * 6.0) * 0.6;
    toward = mix(1.0, toward, smoothstep(40.0, 200.0, distance));
    return mix(0.75, 0.35 + 0.75 * toward, known);
}

/** The faint column of light over the tower, linear, for a sky direction. */
float corpse_tower_beam(vec3 origin, vec3 direction, float seconds) {
    vec2 toTower = params_landmark_or(vec2(MORGUL_TOWER_X, MORGUL_TOWER_Z)) - origin.xz;
    float distance = length(toTower);
    float shown = smoothstep(60.0, 180.0, distance) * (1.0 - smoothstep(3000.0, 4500.0, distance));
    float horizontal = length(direction.xz);
    if (shown <= 0.0 || horizontal < 1e-3) {
        return 0.0;
    }
    vec2 heading = direction.xz / horizontal;
    float along = dot(heading, toTower);
    if (along <= 0.0) {
        return 0.0;
    }
    // how far the ray passes beside the tower, and how high it is above the camera when it does
    float beside = abs(heading.x * toTower.y - heading.y * toTower.x);
    float height = along * direction.y / horizontal;
    // never thinner than a few pixels, so it cannot shimmer when far away
    float width = max(4.0, distance * 0.004);
    float shape = exp(-beside * beside / (width * width)) * 0.8 + exp(-beside / (width * 5.0)) * 0.2;
    float rise = smoothstep(-40.0, 20.0, height) * (1.0 - smoothstep(120.0, 700.0, height));
    float pulse = 0.8 + 0.2 * sin(seconds * CORPSE_TAU * 23.0);
    return shape * rise * shown * pulse;
}

/**
 * Value noise drifting at `velocity` (noise units per second) without ever jumping: two copies, each restarted from
 * a fresh place while it is faded out, crossfaded. Every 200 s period divides the 20-minute wrap.
 */
float corpse_drift_noise(vec2 p, vec2 velocity, float seconds) {
    const float PERIOD = 200.0;
    float phase = seconds / PERIOD;
    float tA = fract(phase);
    float tB = fract(phase + 0.5);
    float seedA = mod(floor(phase), 6.0);
    float seedB = mod(floor(phase + 0.5), 6.0);
    float a = atmos_fbm(p - velocity * (tA * PERIOD) + seedA * vec2(37.1, 17.9), 2);
    float b = atmos_fbm(p - velocity * (tB * PERIOD) + seedB * vec2(23.3, 41.7) + 11.3, 2);
    float w = abs(2.0 * tA - 1.0);
    // keep the contrast steady through the crossfade
    float spread = inversesqrt(w * w + (1.0 - w) * (1.0 - w));
    return (mix(a, b, w) - 0.5) * spread + 0.5;
}

vec3 corpse_grade(RegionLook look, vec3 color) {
    float luma = dot(color, CORPSE_LUMA);
    float glow = corpse_strength(look);
    float shadow = 1.0 - smoothstep(0.0, 0.32, luma);
    float bright = smoothstep(0.45, 0.95, luma);
    // Morgul: drained and cold, a grey-green cast; the highlights turn a sickly green-white; the darks are lifted
    // a little by the corpse-light, so the night stays readable
    vec3 morgul = mix(vec3(luma), color, 0.34) * vec3(0.9, 1.0, 0.94);
    morgul = mix(morgul, vec3(luma) * vec3(0.9, 1.07, 0.93), bright * 0.5);
    morgul *= mix(vec3(0.96), vec3(0.9, 1.0, 1.02), shadow);
    morgul += (morgul * 0.28 + vec3(0.014, 0.03, 0.022)) * shadow * glow;
    // the Paths: dimmer, colder, nearly colourless, a green-blue cast; firelight goes grey and cold
    vec3 dead = mix(vec3(luma), color, 0.22) * vec3(0.82, 0.95, 1.04) * 0.86;
    dead = mix(dead, vec3(luma) * vec3(0.84, 1.02, 1.08), bright * 0.4);
    dead += (dead * 0.18 + vec3(0.006, 0.016, 0.02)) * shadow * glow;
    return mix(morgul, dead, look.variant);
}

void corpse_sky_state(RegionLook look, inout LightState state) {
    // a thin, dead overcast over the vale, heavier over the haunted valleys; no storm (no lightning), no aurora
    state.rain = max(state.rain, mix(0.45, 0.65, look.variant) * look.amount);
    atmosAuroraForce *= 1.0 - look.amount;
}

vec3 corpse_sky(RegionLook look, vec3 background, RegionPixel px, vec3 sun) {
    float variant = look.variant;
    float glow = corpse_strength(look);
    float daylight = smoothstep(-0.12, 0.1, sun.y);
    vec3 direction = px.direction;
    float up = clamp(direction.y, 0.0, 1.0);
    float luma = dot(background, CORPSE_LUMA);
    // drained and dimmed: a cold grey-green over the vale, greener low down; a slate blue-grey over the Paths
    vec3 morgul = mix(vec3(luma), background, 0.25) * mix(vec3(0.84, 1.0, 0.88), vec3(0.78, 0.9, 0.93), smoothstep(0.0, 0.6, up)) * 0.66;
    vec3 dead = mix(vec3(luma), background, 0.2) * vec3(0.72, 0.86, 1.0) * 0.5;
    vec3 sky = mix(morgul, dead, variant);
    // the corpse-light rising off the valley floor lights the sky from below, strongest over the tower
    float spread = mix(corpse_tower_spread(px.origin, direction), 0.6, variant);
    float horizon = exp(-up * mix(6.0, 3.5, smoothstep(0.75, 1.3, spread))) * smoothstep(-0.2, 0.0, direction.y);
    float level = (0.012 + 0.012 * daylight) * glow * spread * corpse_breath(px.seconds) * mix(1.0, 0.5, variant);
    vec3 light = corpse_light(variant);
    sky += light * horizon * level;
    if (MORGUL_TOWER_BEAM > 0.0 && variant < 0.99) {
        float beam = corpse_tower_beam(px.origin, direction, px.seconds);
        sky += CORPSE_MORGUL_LIGHT * beam * MORGUL_TOWER_BEAM * 0.03 * mix(1.0, 0.4, daylight) * glow * (1.0 - variant);
    }
    return mix(background, sky, look.amount);
}

vec3 corpse_cloud(RegionLook look, vec3 cloudColor, RegionPixel px) {
    float variant = look.variant;
    float luma = dot(cloudColor, CORPSE_LUMA);
    vec3 morgul = vec3(luma) * vec3(0.8, 0.94, 0.85) * 0.82;
    vec3 dead = vec3(luma) * vec3(0.72, 0.85, 0.96) * 0.7;
    vec3 tinted = mix(morgul, dead, variant);
    // low cloud catches the corpse-light from below (a screen blend: it shows on dark night cloud, not by day)
    float low = exp(-max(px.direction.y, 0.0) * 4.0);
    float spread = mix(corpse_tower_spread(px.origin, px.direction), 0.6, variant);
    vec3 under = light_tonemap(corpse_light(variant) * 0.008 * corpse_strength(look) * spread * low * mix(1.0, 0.5, variant));
    tinted = 1.0 - (1.0 - tinted) * (1.0 - under);
    return mix(cloudColor, tinted, look.amount);
}

void corpse_fog(RegionLook look, inout vec3 fogColor, inout float light, RegionPixel px, LightState state) {
    float variant = look.variant;
    float glow = corpse_strength(look);
    // under the mountain (or inside the tower) the daylight does not reach the fog
    light = mix(light, 0.12, (1.0 - px.skyExposure) * look.amount);
    // the mist glows by itself: never darker than its own light, which is brightest toward the tower
    float spread = mix(corpse_tower_spread(px.origin, px.direction), 0.75, variant);
    float self = glow * mix(0.24, 0.17, variant) * spread * corpse_breath(px.seconds);
    float emitted = clamp(self / max(light + self, 1e-3), 0.0, 1.0);
    vec3 light3 = corpse_light(variant);
    vec3 tint = light3 * (dot(fogColor, CORPSE_LUMA) / dot(light3, CORPSE_LUMA));
    fogColor = mix(fogColor, tint, emitted * 0.65 * look.amount);
    light = mix(light, max(light, self), look.amount);
}

vec3 corpse_haze(RegionLook look, vec3 color, RegionPixel px, LightState state, vec3 sun) {
    // the surface's slope, from screen derivatives: taken before anything branches
    vec3 edgeX = dFdx(px.point);
    vec3 edgeY = dFdy(px.point);
    if (look.amount < 0.01) {
        return color;
    }
    float amount = look.amount;
    float variant = look.variant;
    float morgul = 1.0 - variant;
    float glow = corpse_strength(look);
    float day = state.sunVisibility * px.skyExposure * (1.0 - 0.4 * state.rain);
    float night = 1.0 - day;
    vec3 light = corpse_light(variant);
    float distance = px.surface ? px.distance : 1e4;
    vec3 world = px.origin + px.point;

    // the mist lying on the ground: thickest where the view skims along the ground, in drifting patches anchored to
    // the land (slow and rising in the vale, a steady march along the Paths)
    float thickness = mix(2.6, 3.4, variant);
    float through = min(distance, thickness / max(abs(px.direction.y), 0.06));
    float patchiness = 0.55;
    if (px.surface && distance < 160.0) {
        vec2 p = world.xz * mix(vec2(0.07), vec2(0.035, 0.12), variant);
        float drift = corpse_drift_noise(p, mix(vec2(0.008, 0.004), vec2(0.02, 0.0), variant), px.seconds);
        patchiness = mix(smoothstep(0.28, 0.78, drift), 0.55, smoothstep(48.0, 160.0, distance));
    }
    float mist = (1.0 - exp(-through * 0.045)) * patchiness * mix(0.5, 0.42, variant) * amount;
    if (!px.surface) {
        mist *= 1.0 - smoothstep(0.0, 0.3, px.direction.y);
    }
    vec3 lit = mix(vec3(0.62, 0.72, 0.66), vec3(0.52, 0.64, 0.7), variant) * mix(0.05, 0.75, day);
    vec3 emit = light * mix(0.2, 0.13, variant) * glow * (0.55 + 0.45 * night) * corpse_breath(px.seconds + 300.0);
    color = mix(color, lit + emit, mist);

    if (morgul > 0.01 && px.surface) {
        // the air between here and the tower faintly lit by it (nothing while the tower is unknown)
        float spread = corpse_tower_spread(px.origin, px.direction);
        float air = 1.0 - exp(-distance * 0.0035);
        color += light * air * max(spread - 0.75, 0.0) * 0.16 * glow * (0.4 + 0.6 * night) * morgul * amount;

        // pale flowers in the grass, glowing faintly and breathing slowly, in drifts across the open ground
        float fade = (1.0 - smoothstep(22.0, 46.0, distance)) * smoothstep(0.2, 0.6, px.skyExposure);
        vec3 normal = cross(edgeX, edgeY);
        normal *= inversesqrt(max(dot(normal, normal), 1e-12));
        normal *= dot(normal, px.direction) > 0.0 ? -1.0 : 1.0;
        float ground = smoothstep(0.82, 0.96, normal.y);
        if (fade * ground > 0.0) {
            vec2 cell = floor(world.xz);
            float pick = atmos_hash(cell * 1.31 + 7.7);
            float drifts = smoothstep(0.4, 0.72, atmos_noise(cell * 0.09 + 3.1));
            if (pick > 1.0 - 0.16 * drifts) {
                vec2 spot = vec2(atmos_hash(cell + 3.7), atmos_hash(cell + 9.1)) * 0.4 + 0.3;
                float r = length(world.xz - cell - spot);
                float bloom = (1.0 - smoothstep(0.035, 0.12, r)) + 0.22 * (1.0 - smoothstep(0.08, 0.3, r));
                float breathe = 0.65 + 0.35 * sin(px.seconds * CORPSE_TAU * (25.0 + floor(mod(pick * 37.0, 15.0))) + pick * 40.0);
                color += vec3(0.64, 0.96, 0.72) * bloom * breathe * fade * ground * mix(0.2, 1.0, night) * glow * 0.3 * morgul * amount;
            }
        }
    }
    return color;
}

#endif
