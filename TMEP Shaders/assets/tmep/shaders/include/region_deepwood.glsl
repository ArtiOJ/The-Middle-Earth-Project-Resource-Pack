#ifndef TMEP_REGION_DEEPWOOD_GLSL
#define TMEP_REGION_DEEPWOOD_GLSL

// Look GRADE_DEEPWOOD, the deep forests (see include/regions.glsl for what each hook is for). One family, its members
// crossfaded by look.variant:
//   0    Fangorn: very old, stuffy, still air; green-brown and dusty, a few shafts of sun through the canopy, a close
//        and slightly hazy distance. Watchful, not evil.
//   0.5  the Old Forest: drowsy, the air thick with a warm golden haze that lies heavy near the ground.
//   1    Mirkwood: dark, sickly and close; murky green-black fog, the canopy shutting out the sky overhead, a low
//        murk creeping over the floor.
// look.extra is the Necromancer's pall: Dol Guldur is Mirkwood with extra 1 (plus the preset's wraith and gloom):
// blacker and colder, the distance sinking into black, a dim rolling smoke for a sky.
// look.ceiling (flags bits 4-7 from the server, 0 to 1) is an option of the look: how hard whatever is above the
// player's eye line falls away into black, growing with its height (the ceiling of a cave, Torech Ungol, Shelob's
// lair). Any member can use it; it scales with the look's amount, so it builds up with the region's border fade.
// The motes and dust hanging in the air are the biomes' ambient particles (real particles), not drawn here.
// px.skyExposure is not used: leaves barely block sky light, so it cannot tell when the player is under the canopy;
// the look's amount and variant drive the darkness, world-space distance and view height shape it.

// the ceiling: nothing darkens up to this many blocks above the eye, then it falls away at this rate per block, to a
// floor that is never quite black, so the shape of the rock above can still be guessed
const float CEILING_START = 0.6;
const float CEILING_RATE = 0.3;
const float CEILING_FLOOR = 0.035;

const vec3 DEEPWOOD_LUMA = vec3(0.2126, 0.7152, 0.0722);
// one full turn per 20 minutes: animations built on it stay continuous when look.seconds wraps
const float DEEPWOOD_CYCLE = 6.2831853 / 1200.0;

/** How much of each member is in effect: x Fangorn, y the Old Forest, z Mirkwood (they add up to 1). */
vec3 deepwood_members(float variant) {
    float v = clamp(variant, 0.0, 1.0);
    float fangorn = clamp(1.0 - 2.0 * v, 0.0, 1.0);
    float mirk = clamp(2.0 * v - 1.0, 0.0, 1.0);
    return vec3(fangorn, 1.0 - fangorn - mirk, mirk);
}

/** A slow wandering offset for noise lookups, periodic over the 20 minute wrap of look.seconds. */
vec2 deepwood_drift(float seconds, float radius) {
    float a = seconds * DEEPWOOD_CYCLE;
    return vec2(sin(a * 3.0) + 0.4 * sin(a * 7.0 + 1.3), cos(a * 2.0) + 0.4 * cos(a * 5.0 + 0.7)) * radius;
}

vec3 deepwood_grade(RegionLook look, vec3 color) {
    vec3 m = deepwood_members(look.variant);
    float pall = clamp(look.extra, 0.0, 1.0);
    color = max(color, vec3(0.0));
    float luma = dot(color, DEEPWOOD_LUMA);
    // Fangorn: some colour drained, a brown cast over the greens, highlights a touch soft and the blacks lifted by
    // the dust hanging in the air
    vec3 fangorn = mix(vec3(luma), color, 0.8) * vec3(1.03, 1.0, 0.83);
    fangorn = mix(fangorn, fangorn * (1.0 - 0.12 * fangorn), 0.6) + vec3(0.02, 0.019, 0.01);
    // the Old Forest: everything gilded and low in contrast, as if seen through warm syrup
    vec3 gold = mix(vec3(luma), color, 0.88) * vec3(1.08, 0.99, 0.7);
    gold = mix(gold, vec3(luma) * vec3(1.16, 0.98, 0.58) + vec3(0.055, 0.042, 0.012), 0.24);
    // Mirkwood: drained to sickly greens and darker, but with a floor so the path stays readable
    vec3 sick = mix(vec3(luma), color, 0.52) * vec3(0.88, 1.0, 0.78);
    sick = pow(sick, vec3(1.1)) * 0.8 + vec3(0.007, 0.01, 0.006);
    // the pall: colder, greyer, darker still (the preset's gloom crushes on top of this)
    vec3 shadowed = mix(vec3(dot(sick, DEEPWOOD_LUMA)), sick, 0.55) * vec3(0.86, 0.95, 0.97) * 0.86 + vec3(0.003, 0.005, 0.006);
    sick = mix(sick, shadowed, pall);
    return fangorn * m.x + gold * m.y + sick * m.z;
}

void deepwood_sky_state(RegionLook look, inout LightState state) {
    // a thin veil over Fangorn (the sun still breaks through), a heavy haze over the Old Forest, a near-closed lid
    // over Mirkwood and a closed one over Dol Guldur; no storm (no lightning)
    vec3 m = deepwood_members(look.variant);
    float cover = dot(m, vec3(0.15, 0.32, 0.62)) + 0.25 * clamp(look.extra, 0.0, 1.0);
    state.rain = max(state.rain, min(cover, 0.9) * look.amount);
}

vec3 deepwood_sky(RegionLook look, vec3 background, RegionPixel px, vec3 sun) {
    vec3 m = deepwood_members(look.variant);
    float pall = clamp(look.extra, 0.0, 1.0);
    float luma = dot(background, DEEPWOOD_LUMA);
    float up = clamp(px.direction.y, 0.0, 1.0);
    float low = 1.0 - smoothstep(0.0, 0.35, up);
    float facing = max(dot(px.direction, sun), 0.0);
    float day = smoothstep(-0.1, 0.12, sun.y);
    // Fangorn: a pale, dusty green-grey sky, thicker towards the horizon
    vec3 fangorn = mix(background, vec3(luma) * vec3(0.92, 1.0, 0.8), 0.4 + 0.3 * low) * 0.85;
    // the Old Forest: the sky drowned in golden haze, glowing broadly around the sun
    vec3 gold = mix(background, vec3(luma) * vec3(1.25, 1.0, 0.55), 0.7) * 0.95;
    gold += vec3(1.0, 0.66, 0.26) * (pow(facing, 3.0) * 0.35 + low * 0.06) * day;
    // Mirkwood: barely there, dim and sick
    vec3 sick = vec3(luma) * vec3(0.72, 0.84, 0.56) * mix(0.32, 0.2, up);
    if (pall > 0.01) {
        // Dol Guldur: a low lid of dark smoke rolling slowly, faintly lit where the sun is behind it
        vec2 across = px.direction.xz / max(px.direction.y + 0.2, 0.1);
        float smoke = atmos_fbm(across * 0.9 + deepwood_drift(px.seconds, 0.8), 3);
        vec3 lid = vec3(0.045, 0.052, 0.05) * mix(0.15, 1.0, day) * mix(0.45, 1.35, smoke);
        lid += vec3(0.11, 0.13, 0.09) * pow(facing, 6.0) * day * smoke;
        sick = mix(sick, lid, pall * 0.85);
    }
    vec3 look_sky = fangorn * m.x + gold * m.y + sick * m.z;
    return mix(background, look_sky, clamp(look.amount, 0.0, 1.0));
}

vec3 deepwood_cloud(RegionLook look, vec3 cloudColor, RegionPixel px) {
    vec3 m = deepwood_members(look.variant);
    float pall = clamp(look.extra, 0.0, 1.0);
    float luma = dot(cloudColor, DEEPWOOD_LUMA);
    vec3 fangorn = mix(cloudColor, vec3(luma) * vec3(0.96, 1.0, 0.86), 0.45) * 0.9;
    vec3 gold = mix(cloudColor, vec3(luma) * vec3(1.12, 0.98, 0.7), 0.65);
    vec3 sick = vec3(luma) * vec3(0.64, 0.74, 0.56) * mix(0.55, 0.3, pall);
    return mix(cloudColor, fangorn * m.x + gold * m.y + sick * m.z, clamp(look.amount, 0.0, 1.0));
}

void deepwood_fog(RegionLook look, inout vec3 fogColor, inout float light, RegionPixel px, LightState state) {
    vec3 m = deepwood_members(look.variant);
    float amount = clamp(look.amount, 0.0, 1.0);
    float up = clamp(px.direction.y, 0.0, 1.0);
    float facing = max(dot(px.direction, state.sun), 0.0);
    // the dust (Fangorn) and the golden air (the Old Forest) light up towards the sun
    float glow = pow(facing, 3.0) * state.sunVisibility * (1.0 - state.rain * 0.5) * dot(m, vec3(0.3, 0.6, 0.0)) * amount;
    fogColor = mix(fogColor, fogColor * vec3(1.12, 1.04, 0.8), glow);
    light *= 1.0 + glow;
    // the canopy closes overhead: the fog seen looking up is in its shade, deepest in Mirkwood
    light *= 1.0 - smoothstep(0.05, 0.8, up) * dot(m, vec3(0.25, 0.2, 0.5)) * amount;
    // a floor, so at night the fog reads as murk and the distance does not become a void; a cave (a ceiling option) has
    // no day or night, so its fog keeps a steady dim light
    float floorLight = max(dot(m, vec3(0.14, 0.14, 0.3)), 0.34 * clamp(look.ceiling, 0.0, 1.0));
    light = mix(light, max(light, floorLight), amount);
}

vec3 deepwood_haze(RegionLook look, vec3 color, RegionPixel px, LightState state, vec3 sun) {
    float amount = clamp(look.amount, 0.0, 1.0);
    if (amount < 0.01) {
        return color;
    }
    vec3 m = deepwood_members(look.variant);
    float pall = clamp(look.extra, 0.0, 1.0);
    float dist = min(px.distance, 600.0);
    float up = px.direction.y;
    float day = state.sunVisibility * (1.0 - state.rain * 0.6);

    // shafts of sun through the canopy (Fangorn, golden in the Old Forest): columns along the sun direction, fixed
    // in the world, sampled along the first stretch of the view ray and strongest looking towards the sun
    float shafts = amount * (m.x + m.y * 0.75) * (1.0 - pall) * day * smoothstep(0.08, 0.3, sun.y);
    if (shafts > 0.01) {
        vec3 side = normalize(cross(sun, vec3(0.0, 1.0, 0.0)) + vec3(1e-4, 0.0, 0.0));
        vec3 across = cross(sun, side);
        float reach = min(dist, 26.0);
        vec2 sway = deepwood_drift(px.seconds, 0.12);
        float lit = 0.0;
        float previous = 0.0;
        for (int i = 1; i <= 8; i++) {
            float f = float(i) / 8.0;
            float t = reach * f * (0.6 + 0.4 * f);
            vec3 p = px.origin + px.direction * t;
            float n = atmos_noise(vec2(dot(p, side), dot(p, across)) * 0.1 + sway);
            lit += smoothstep(0.68, 0.84, n) * (t - previous);
            previous = t;
        }
        float phase = 0.25 + 0.75 * pow(max(dot(px.direction, sun), 0.0), 4.0);
        vec3 shaftColor = mix(vec3(1.0, 0.93, 0.72), vec3(1.0, 0.78, 0.42), m.y / max(m.x + m.y, 1e-3));
        color += shaftColor * (lit / 26.0) * phase * shafts * 0.45;
    }

    // the Old Forest's thick golden air: a warm veil that swells and settles slowly and lies heaviest low down
    float goldAir = amount * m.y;
    if (goldAir > 0.01) {
        float t = min(dist, 48.0);
        vec3 p = px.origin + px.direction * (t * 0.5);
        float swell = atmos_fbm(p.xz * 0.045 + vec2(p.y * 0.07, 0.0) + deepwood_drift(px.seconds, 0.6), 2);
        float thick = (1.0 - exp(-t * 0.05)) * mix(0.55, 1.25, swell) * mix(1.0, 0.55, smoothstep(0.0, 0.6, up));
        vec3 veil = vec3(0.8, 0.63, 0.3) * (mix(0.07, 0.8, state.sunVisibility) + 0.05 * state.moonVisibility);
        color = mix(color, veil, clamp(thick * 0.32 * goldAir, 0.0, 0.45));
    }

    float mirk = amount * m.z;
    if (mirk > 0.01) {
        // the canopy: whatever is above the eye, leaves and the slivers of sky between them, sinks into shade
        color *= 1.0 - smoothstep(0.0, 0.6, up) * mirk * mix(0.42, 0.62, pall);
        // a low murk pooling over the forest floor: exponential height fog from about the player's feet, integrated
        // along the ray, its thickness wandering slowly in the world
        const float SCALE = 1.0;
        float rise = max(up * dist, -24.0);
        float column = abs(rise) > 1e-3 ? SCALE * (1.0 - exp(-rise / SCALE)) / up : dist;
        float murk = exp(-1.4 / SCALE) * max(column, 0.0) * 0.05;
        vec3 p = px.origin + px.direction * min(dist, 14.0);
        murk *= mix(0.5, 1.4, atmos_noise(p.xz * 0.08 + deepwood_drift(px.seconds, 0.5)));
        vec3 murkColor = vec3(0.09, 0.11, 0.075) * (mix(0.25, 1.0, state.sunVisibility) + 0.15 * state.moonVisibility);
        color = mix(color, murkColor, clamp(murk, 0.0, 0.55) * mirk);
    }

    // Dol Guldur's pall: colder and greyer, and the distance sinking into black
    float shadow = amount * pall;
    if (shadow > 0.01) {
        float l = dot(color, DEEPWOOD_LUMA);
        color = mix(color, vec3(l) * vec3(0.8, 0.9, 0.97), shadow * 0.45);
        float far = 1.0 - exp(-dist * 0.03);
        color = mix(color, vec3(0.01, 0.013, 0.014), far * shadow * 0.5);
    }

    // the ceiling falls away into black: how far above the eye line this pixel's surface is (the sky counts as very
    // high). World-space, so it holds still as the player turns, and a function of height alone, so close walls at eye
    // height stay readable
    float ceiling = clamp(look.ceiling, 0.0, 1.0) * amount;
    if (ceiling > 0.005) {
        float above = max(px.point.y - CEILING_START, 0.0);
        color *= mix(1.0, CEILING_FLOOR, ceiling * (1.0 - exp(-above * CEILING_RATE)));
    }
    return color;
}

#endif
