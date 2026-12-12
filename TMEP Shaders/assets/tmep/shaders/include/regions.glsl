#ifndef TMEP_REGIONS_GLSL
#define TMEP_REGIONS_GLSL

// The region looks. Each look (a GRADE_* style from 9 up) lives in its own include/region_<look>.glsl and provides
// the six hooks below, prefixed with its name. This file only routes each pass to the look in effect; the passes
// call region_*() and never the looks directly.
//
//   vec3 <look>_grade(RegionLook look, vec3 color)
//       grade.fsh. The full-strength colour grade, display space; the caller mixes it in by look.amount.
//   void <look>_sky_state(RegionLook look, inout LightState state)
//       sky.fsh and clouds.fsh, before anything is shaded: overcast (state.rain), atmosStorm, atmosAuroraForce.
//       Scale every change by look.amount. state.rain here only darkens and covers the sky: it makes no rain.
//   vec3 <look>_sky(RegionLook look, vec3 background, RegionPixel px, vec3 sun)
//       sky.fsh. The open sky behind the clouds, linear (before tonemapping).
//   vec3 <look>_cloud(RegionLook look, vec3 cloudColor, RegionPixel px)
//       sky.fsh. Cloud colour, display space (after tonemapping).
//   void <look>_fog(RegionLook look, inout vec3 fogColor, inout float light, RegionPixel px, LightState state)
//       region_pass.glsl (the regions pass right after haze). Colour and brightness of the region fog (density comes from the datapack), display space.
//   vec3 <look>_haze(RegionLook look, vec3 color, RegionPixel px, LightState state, vec3 sun)
//       region_pass.glsl, after the region fog, every outdoor pixel (sky and blocks). World-space volumetric effects:
//       ground mist, drifting snow, glows. Display space. Not run on the Low quality level (no haze pass there).
//
// Rules for looks: no screen-space overlays (things must sit in the world and move with it), everything scaled by
// look.amount so borders fade cleanly, and nothing expensive unless look.amount > 0.

#include <tmep:shader_params.glsl>
#include <tmep:atmosphere.glsl>

/** One pixel as the region hooks see it. */
struct RegionPixel {
    vec3 origin;       // camera position in world space
    vec3 direction;    // the view ray, normalised
    vec3 point;        // camera-relative position of what this pixel shows (direction * distance for the sky)
    float distance;    // distance to it; 1e4 for the open sky
    bool surface;      // true when a block or distant terrain is behind this pixel, false for the sky
    vec2 uv;           // screen position, 0 to 1
    float skyExposure; // 0 deep underground or indoors, 1 under open sky (the camera's own sky light)
    float seconds;     // game time in seconds (wraps every 20 minutes)
};

RegionPixel region_pixel(vec3 origin, vec3 direction, vec3 point, bool surface, vec2 uv, float skyExposure) {
    RegionPixel px;
    px.origin = origin;
    px.direction = direction;
    px.point = point;
    px.distance = surface ? length(point) : 1e4;
    px.surface = surface;
    px.uv = uv;
    px.skyExposure = skyExposure;
    px.seconds = GameTime * 1200.0;
    return px;
}

#include <tmep:region_corpse.glsl>
#include <tmep:region_marsh.glsl>
#include <tmep:region_deepwood.glsl>
#include <tmep:region_snow.glsl>
#include <tmep:region_elven.glsl>
#include <tmep:region_arid.glsl>
#include <tmep:region_garden.glsl>

bool region_active(RegionLook look) {
    return look.style >= GRADE_CORPSE && look.amount > 0.001;
}

vec3 region_grade(RegionLook look, vec3 color) {
    if (look.style == GRADE_CORPSE) return corpse_grade(look, color);
    if (look.style == GRADE_MARSH) return marsh_grade(look, color);
    if (look.style == GRADE_DEEPWOOD) return deepwood_grade(look, color);
    if (look.style == GRADE_SNOW) return snow_grade(look, color);
    if (look.style == GRADE_ELVEN) return elven_grade(look, color);
    if (look.style == GRADE_ARID) return arid_grade(look, color);
    if (look.style == GRADE_GARDEN) return garden_grade(look, color);
    return color;
}

void region_sky_state(RegionLook look, inout LightState state) {
    if (!region_active(look)) return;
    if (look.style == GRADE_CORPSE) corpse_sky_state(look, state);
    else if (look.style == GRADE_MARSH) marsh_sky_state(look, state);
    else if (look.style == GRADE_DEEPWOOD) deepwood_sky_state(look, state);
    else if (look.style == GRADE_SNOW) snow_sky_state(look, state);
    else if (look.style == GRADE_ELVEN) elven_sky_state(look, state);
    else if (look.style == GRADE_ARID) arid_sky_state(look, state);
    else if (look.style == GRADE_GARDEN) garden_sky_state(look, state);
}

vec3 region_sky(RegionLook look, vec3 background, RegionPixel px, vec3 sun) {
    if (!region_active(look)) return background;
    if (look.style == GRADE_CORPSE) return corpse_sky(look, background, px, sun);
    if (look.style == GRADE_MARSH) return marsh_sky(look, background, px, sun);
    if (look.style == GRADE_DEEPWOOD) return deepwood_sky(look, background, px, sun);
    if (look.style == GRADE_SNOW) return snow_sky(look, background, px, sun);
    if (look.style == GRADE_ELVEN) return elven_sky(look, background, px, sun);
    if (look.style == GRADE_ARID) return arid_sky(look, background, px, sun);
    if (look.style == GRADE_GARDEN) return garden_sky(look, background, px, sun);
    return background;
}

vec3 region_cloud(RegionLook look, vec3 cloudColor, RegionPixel px) {
    if (!region_active(look)) return cloudColor;
    if (look.style == GRADE_CORPSE) return corpse_cloud(look, cloudColor, px);
    if (look.style == GRADE_MARSH) return marsh_cloud(look, cloudColor, px);
    if (look.style == GRADE_DEEPWOOD) return deepwood_cloud(look, cloudColor, px);
    if (look.style == GRADE_SNOW) return snow_cloud(look, cloudColor, px);
    if (look.style == GRADE_ELVEN) return elven_cloud(look, cloudColor, px);
    if (look.style == GRADE_ARID) return arid_cloud(look, cloudColor, px);
    if (look.style == GRADE_GARDEN) return garden_cloud(look, cloudColor, px);
    return cloudColor;
}

void region_fog(RegionLook look, inout vec3 fogColor, inout float light, RegionPixel px, LightState state) {
    if (!region_active(look)) return;
    if (look.style == GRADE_CORPSE) corpse_fog(look, fogColor, light, px, state);
    else if (look.style == GRADE_MARSH) marsh_fog(look, fogColor, light, px, state);
    else if (look.style == GRADE_DEEPWOOD) deepwood_fog(look, fogColor, light, px, state);
    else if (look.style == GRADE_SNOW) snow_fog(look, fogColor, light, px, state);
    else if (look.style == GRADE_ELVEN) elven_fog(look, fogColor, light, px, state);
    else if (look.style == GRADE_ARID) arid_fog(look, fogColor, light, px, state);
    else if (look.style == GRADE_GARDEN) garden_fog(look, fogColor, light, px, state);
}

vec3 region_haze(RegionLook look, vec3 color, RegionPixel px, LightState state, vec3 sun) {
    if (!region_active(look)) return color;
    if (look.style == GRADE_CORPSE) return corpse_haze(look, color, px, state, sun);
    if (look.style == GRADE_MARSH) return marsh_haze(look, color, px, state, sun);
    if (look.style == GRADE_DEEPWOOD) return deepwood_haze(look, color, px, state, sun);
    if (look.style == GRADE_SNOW) return snow_haze(look, color, px, state, sun);
    if (look.style == GRADE_ELVEN) return elven_haze(look, color, px, state, sun);
    if (look.style == GRADE_ARID) return arid_haze(look, color, px, state, sun);
    if (look.style == GRADE_GARDEN) return garden_haze(look, color, px, state, sun);
    return color;
}

#endif
