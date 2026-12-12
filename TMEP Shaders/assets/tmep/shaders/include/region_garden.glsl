#ifndef TMEP_REGION_GARDEN_GLSL
#define TMEP_REGION_GARDEN_GLSL

// Look GRADE_GARDEN: see include/regions.glsl for what each hook is for.
//
// Variant 0, Isengard before the fall: a tended green garden around the black tower. Rich, deep greens, clean bright
// air, a calm and orderly beauty with the faintest cool sternness in the shadows (Orthanc's black stone). Still air.
// Variant 1, Rohan: the Riddermark. Golden-green grass, a deep clear sky and long views, and wind: big soft cloud
// shadows racing over the land, gusts sweeping the grass in bright travelling bands, and wind-combed streamers of
// high cloud moving across the sky.
//
// Region values used: variant (Isengard 0 to Rohan 1), wind (how windy: drives the racing cloud shadows, the gusts
// over the grass and the sky streamers; below about 0.15 there is none), extra (how much of the sky the shadow-casting
// clouds cover: 0 a few, 1 many).

const vec3 GARDEN_LUMA = vec3(0.2126, 0.7152, 0.0722);
const float GARDEN_PI = 3.14159265;
const float GARDEN_TAU = 6.2831853;
// the prevailing wind of the Mark comes off the west and runs east, a little south (+x is east, +z is south)
const vec2 GARDEN_WIND = vec2(0.9578263, 0.2873479);
const vec2 GARDEN_ACROSS = vec2(-0.2873479, 0.9578263);
// cloud shadows race over the ground at this speed (blocks per second); the high streamers run faster
const float GARDEN_SHADOW_SPEED = 12.0;
const float GARDEN_STREAMER_SPEED = 24.0;
const float GARDEN_SHADOW_SCALE = 260.0;
const float GARDEN_CLOUD_HEIGHT = 320.0;

/** How windy it is, 0 to 1, already faded by the look's amount. Isengard's still air gives none. */
float garden_windiness(RegionLook look) {
    return smoothstep(0.15, 0.75, look.wind) * look.amount;
}

/**
 * Two-octave noise carried along by a constant velocity, without the jump when the clock wraps (every 20 minutes):
 * two copies half a period apart crossfade, each jumping only while it is faded out. The blend reads as cloud forming
 * and dissolving as it drifts; the contrast is restored so it does not go flat while the two are mixed.
 */
float garden_drift(vec2 p, vec2 velocity, float seconds, vec2 seed) {
    float a = mod(seconds, 1200.0);
    float b = mod(seconds + 600.0, 1200.0);
    float wa = sin(GARDEN_PI * a / 1200.0);
    wa *= wa;
    float wb = 1.0 - wa;
    float na = atmos_fbm(p - velocity * a + seed, 2);
    float nb = atmos_fbm(p - velocity * b + seed + vec2(37.1, 11.7), 2);
    float n = na * wa + nb * wb;
    return 0.5 + (n - 0.5) / sqrt(wa * wa + wb * wb);
}

vec3 garden_isengard_grade(vec3 color) {
    float luma = dot(color, GARDEN_LUMA);
    vec3 graded = mix(vec3(luma), color, 1.14);
    // rich, deep emerald greens: less red and blue in them, a little deeper
    float green = smoothstep(0.0, 0.1, color.g - max(color.r, color.b));
    graded = mix(graded, graded * vec3(0.88, 1.0, 0.9) * 0.95, green * 0.6);
    // the faintest cool sternness in the shadows, clean bright highlights
    float shadow = 1.0 - smoothstep(0.04, 0.42, luma);
    graded *= mix(vec3(1.0), vec3(0.95, 0.98, 1.05), shadow * 0.7);
    float high = smoothstep(0.55, 0.95, luma);
    graded = mix(graded, graded * 1.02 + 0.012, high * 0.5);
    graded = pow(clamp(graded, 0.0, 1.0), vec3(0.97));
    return mix(graded, graded * graded * (3.0 - 2.0 * graded), 0.12);
}

vec3 garden_rohan_grade(vec3 color) {
    float luma = dot(color, GARDEN_LUMA);
    vec3 graded = mix(vec3(luma), color, 1.1);
    // green turns golden-green: a touch more red, a touch less blue in the grass
    float grass = smoothstep(0.0, 0.12, color.g - color.b) * smoothstep(-0.06, 0.04, color.g - color.r);
    graded.r += grass * 0.1 * color.g;
    graded.b *= 1.0 - grass * 0.1;
    // warm sunlit highlights over a cool clear-sky fill in the shadows: crisp, clear air
    float high = smoothstep(0.45, 0.95, luma);
    float shadow = 1.0 - smoothstep(0.04, 0.4, luma);
    graded *= mix(vec3(1.0), vec3(1.05, 1.02, 0.93), high);
    graded *= mix(vec3(1.0), vec3(0.95, 0.99, 1.06), shadow * 0.6);
    // bright and open: the mid-tones lifted a little, mild contrast
    graded = pow(clamp(graded, 0.0, 1.0), vec3(0.95));
    return mix(graded, graded * graded * (3.0 - 2.0 * graded), 0.1);
}

vec3 garden_grade(RegionLook look, vec3 color) {
    return mix(garden_isengard_grade(color), garden_rohan_grade(color), clamp(look.variant, 0.0, 1.0));
}

void garden_sky_state(RegionLook look, inout LightState state) {
}

vec3 garden_sky(RegionLook look, vec3 background, RegionPixel px, vec3 sun) {
    float variant = clamp(look.variant, 0.0, 1.0);
    float up = clamp(px.direction.y, 0.0, 1.0);
    float dayHigh = smoothstep(0.05, 0.35, sun.y);
    // a deep, clear blue overhead in Rohan; a clean, faintly cool sky over Isengard
    vec3 deep = mix(vec3(0.95, 0.99, 1.05), vec3(0.84, 0.94, 1.1), variant);
    background *= mix(vec3(1.0), deep, smoothstep(0.12, 0.9, up) * dayHigh * look.amount);

    // high streamers combed out by the wind, running across the sky (Rohan only: they follow the wind)
    float windy = garden_windiness(look);
    if (windy > 0.01 && px.direction.y > 0.02) {
        vec2 plane = px.origin.xz + px.direction.xz / (px.direction.y + 0.06) * 1400.0;
        vec2 frame = vec2(dot(plane, GARDEN_WIND) / 3000.0, dot(plane, GARDEN_ACROSS) / 420.0);
        float n = garden_drift(frame, vec2(GARDEN_STREAMER_SPEED / 3000.0, 0.0), px.seconds, vec2(5.3, 1.7));
        float streak = smoothstep(0.56, 0.8, n) * smoothstep(0.02, 0.22, px.direction.y);
        float daylight = smoothstep(-0.1, 0.25, sun.y);
        float low = smoothstep(-0.12, 0.04, sun.y) * (1.0 - smoothstep(0.06, 0.35, sun.y));
        float facing = max(dot(px.direction, sun), 0.0);
        vec3 veil = mix(vec3(0.004, 0.005, 0.008), vec3(0.3, 0.31, 0.33), daylight);
        veil = mix(veil, vec3(0.55, 0.3, 0.18) * smoothstep(-0.12, 0.02, sun.y), low * 0.7);
        veil *= 1.0 + 1.5 * pow(facing, 8.0) * daylight;
        background = mix(background, veil, streak * windy * 0.32);
    }
    return background;
}

vec3 garden_cloud(RegionLook look, vec3 cloudColor, RegionPixel px) {
    float luma = dot(cloudColor, GARDEN_LUMA);
    float lit = smoothstep(0.28, 0.85, luma);
    // Isengard: clean white, the shaded sides a little cool
    vec3 calm = cloudColor * mix(vec3(0.97, 0.99, 1.03), vec3(1.01, 1.01, 1.0), lit);
    // Rohan: crisp bright cumulus, whiter tops and blue-grey undersides
    vec3 crisp = mix(vec3(luma), cloudColor, 0.88) * mix(vec3(0.94, 0.97, 1.04), vec3(1.05, 1.05, 1.03), lit);
    vec3 graded = mix(calm, crisp, clamp(look.variant, 0.0, 1.0));
    return mix(cloudColor, clamp(graded, 0.0, 1.0), look.amount);
}

void garden_fog(RegionLook look, inout vec3 fogColor, inout float light, RegionPixel px, LightState state) {
    // whatever fog drifts in is clean, clear air: pale and faintly blue, never grey murk
    vec3 clean = mix(vec3(0.76, 0.85, 0.94), vec3(0.84, 0.88, 0.93), clamp(look.variant, 0.0, 1.0));
    fogColor = mix(fogColor, clean, 0.35 * look.amount);
}

vec3 garden_haze(RegionLook look, vec3 color, RegionPixel px, LightState state, vec3 sun) {
    float windy = garden_windiness(look);
    if (windy < 0.01 || !px.surface) {
        return color;
    }
    vec3 world = px.origin + px.point;

    // big soft cloud shadows racing over the land with the wind, cast along the sun so they slide over hills
    float sunlit = state.sunVisibility * (1.0 - state.rain) * smoothstep(0.04, 0.3, sun.y) * px.skyExposure;
    if (sunlit > 0.01) {
        vec2 ground = world.xz + sun.xz / max(sun.y, 0.2) * max(GARDEN_CLOUD_HEIGHT - world.y, 0.0);
        float field = garden_drift(ground / GARDEN_SHADOW_SCALE, GARDEN_WIND * (GARDEN_SHADOW_SPEED / GARDEN_SHADOW_SCALE), px.seconds, vec2(3.1, 8.4));
        float cover = mix(0.64, 0.46, clamp(look.extra, 0.0, 1.0));
        float shadow = smoothstep(cover - 0.07, cover + 0.07, field);
        float strength = 0.32 * windy * sunlit * mix(0.45, 1.0, exp(-px.distance / 1600.0));
        // shade cools toward the blue sky light; the gaps between are a touch sunnier
        vec3 shade = mix(vec3(1.0 + 0.08 * strength), vec3(1.0) - strength * vec3(1.0, 0.92, 0.75), shadow);
        color *= shade;
    }

    // gusts sweeping the grass: bright bands where the blades bend over, travelling downwind in groups. The wave
    // speeds are whole cycles per 20 minutes, so the clock wrapping never makes them jump.
    float near = 1.0 - smoothstep(60.0, 150.0, px.distance);
    if (near > 0.01) {
        float grass = smoothstep(0.015, 0.08, color.g - color.b) * smoothstep(-0.01, 0.03, color.g - color.r * 0.97);
        if (grass > 0.01) {
            float along = dot(world.xz, GARDEN_WIND);
            float across = dot(world.xz, GARDEN_ACROSS);
            float warp = atmos_noise(vec2(along / 60.0, across / 28.0)) * 3.0;
            float phase = px.seconds / 1200.0;
            // 36-block bands and 240-block groups, both moving at 9 blocks a second
            float band = sin(GARDEN_TAU * (along / 36.0 - 300.0 * phase) + warp);
            float group = 0.5 + 0.5 * sin(GARDEN_TAU * (along / 240.0 - 45.0 * phase) + warp * 0.6 + sin(across / 90.0) * 1.5);
            float gust = smoothstep(0.2, 1.0, band) * smoothstep(0.35, 0.9, group);
            color = mix(color, color * vec3(1.2, 1.17, 1.04), gust * grass * near * windy * 0.6);
        }
    }
    return color;
}

#endif
