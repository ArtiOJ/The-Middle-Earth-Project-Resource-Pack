#ifndef TMEP_SHADER_PARAMS_GLSL
#define TMEP_SHADER_PARAMS_GLSL

#include <tmep:precision.glsl>

const int PARAM_HEAT = 0;
const int PARAM_FOG_COLOR = 1;
const int PARAM_FOG_DENSITY = 2;
const int PARAM_GRADE_STYLE = 3;
const int PARAM_GRADE_AMOUNT = 4;
const int PARAM_WRAITH = 5;
const int PARAM_GLOOM = 6;
const int PARAM_FLAGS = 7;
const int PARAM_EMITTER_X = 8;
const int PARAM_EMITTER_Y = 9;
const int PARAM_EMITTER_Z = 10;
const int PARAM_EMITTER_POWER = 11;
// written by the datapack's region blending: 0 deep inside a region, rising to 1 at its edge (0 also when a region
// is set by hand, so a manual region is always full strength)
const int PARAM_REGION_FADE = 12;
// which member of a look's family this place is (0 to 1), e.g. the ash plain (0) or the eastern wastes (1) of Mordor
const int PARAM_VARIANT = 13;
const int PARAM_WIND = 14;
// a value each look may use as it likes (see the look's include/region_<look>.glsl)
const int PARAM_EXTRA = 15;
// the region's landmark (Mount Doom for Mordor, the tower for Minas Morgul), world X and Z + 32768; 0 means none
const int PARAM_LANDMARK_X = 16;
const int PARAM_LANDMARK_Z = 17;
// the two mist zones nearest the player, MIST_ZONE_SLOTS raw values each (layout in include/mist_zones.glsl)
const int PARAM_MIST_ZONE = 18;
const int MIST_ZONE_SLOTS = 6;
const int MIST_ZONE_COUNT = 2;

const int SMOOTH_HEAT = 0;
const int SMOOTH_FOG_R = 1;
const int SMOOTH_FOG_G = 2;
const int SMOOTH_FOG_B = 3;
const int SMOOTH_FOG_DENSITY = 4;
const int SMOOTH_GRADE_STYLE = 5;
const int SMOOTH_GRADE_AMOUNT = 6;
const int SMOOTH_WRAITH = 7;
const int SMOOTH_GLOOM = 8;
const int SMOOTH_ASH = 9;
const int SMOOTH_AURORA = 10;
const int SMOOTH_EERIE = 11;
const int SMOOTH_EMITTER_STRENGTH = 12;
const int SMOOTH_EMITTER_RADIUS = 13;
const int SMOOTH_SURFACED = 14;
const int SMOOTH_RAIN_SCREEN = 15;
const int SMOOTH_TRANSPARENCY = 16;
const int SMOOTH_VARIANT = 17;
const int SMOOTH_WIND = 18;
const int SMOOTH_EXTRA = 19;
const int SMOOTH_LANDMARK_X = 20;
const int SMOOTH_LANDMARK_Z = 21;
// each mist zone's strength, fading in when a zone is first sent and out when it is dropped, and the key of the zone
// that strength belongs to (a slot taken over by another zone starts again from nothing)
const int SMOOTH_MIST_0 = 22;
const int SMOOTH_MIST_1 = 23;
const int SMOOTH_MIST_KEY_0 = 24;
const int SMOOTH_MIST_KEY_1 = 25;
// the game time this frame was eased at, to 24 bits, so every value above eases per second and not per frame
const int SMOOTH_CLOCK = 26;
// carried in PARAM_FLAGS above the four flag bits (1 ash, 2 aurora, 4 eerie sky, 8 arid): bits 4-7 are how hard the
// ceiling falls away into black (0 to 15, a look's option; the deepwood look uses it), bits 8-11 how venom-sick the
// player is (0 to 15; per player, not per region, so the border fade does not touch it)
const int SMOOTH_CEILING = 27;
const int SMOOTH_VENOM = 28;
const int SMOOTH_COUNT = 29;

const int GRADE_NONE = 0;
const int GRADE_MORDOR = 1;
const int GRADE_BARROW = 2;
const int GRADE_LORIEN = 3;
const int GRADE_SHIRE = 4;
const int GRADE_MORIA = 5;
const int GRADE_ANGMAR = 6;
const int GRADE_MORDOR_EAST = 7;
const int GRADE_MOUNT_DOOM = 8;
// the region looks; each lives in its own include/region_<look>.glsl, wired up by include/regions.glsl
const int GRADE_CORPSE = 9;     // Minas Morgul (variant 0), Paths of the Dead (1)
const int GRADE_MARSH = 10;     // the Dead Marshes
const int GRADE_DEEPWOOD = 11;  // Fangorn (0), the Old Forest (0.5), Mirkwood (1); Dol Guldur is Mirkwood with wraith
const int GRADE_SNOW = 12;      // Caradhras and the high Misty Mountains (0, storm), Forodwaith (1, still cold)
const int GRADE_ELVEN = 13;     // Rivendell (0), the Grey Havens (1)
const int GRADE_ARID = 14;      // Harad and the deserts (0), the Desolation of Smaug (1)
const int GRADE_GARDEN = 15;    // Isengard's gardens before the fall (0), Rohan (1)

float params_get(sampler2D params, int index) {
    vec4 texel = texelFetch(params, ivec2(index, 0), 0);
    return texel.a > 0.5 ? precise_decode(texel) : 0.0;
}

float params_transparency_off_seconds(sampler2D params) {
    vec4 texel = texelFetch(params, ivec2(SMOOTH_TRANSPARENCY, 0), 0);
    if (texel.b < 0.5) {
        return -1.0;
    }
    return fract(GameTime - precise_decode(texel) + 1.0) * 1200.0;
}

float params_surfaced_seconds(sampler2D params) {
    vec4 texel = texelFetch(params, ivec2(SMOOTH_SURFACED, 0), 0);
    if (texel.b < 0.5) {
        return 1e4;
    }
    return fract(GameTime - precise_decode(texel) + 1.0) * 1200.0;
}

vec3 params_fog_color(sampler2D params) {
    return vec3(params_get(params, SMOOTH_FOG_R), params_get(params, SMOOTH_FOG_G), params_get(params, SMOOTH_FOG_B));
}

int params_grade_style(sampler2D params) {
    return int(round(params_get(params, SMOOTH_GRADE_STYLE) * 15.0));
}

/** How far the Mordor region look is in effect, 0 to 1, following the region's smoothed grade amount. */
float params_mordor(sampler2D params) {
    int style = params_grade_style(params);
    return style == GRADE_MORDOR || style == GRADE_MORDOR_EAST ? params_get(params, SMOOTH_GRADE_AMOUNT) : 0.0;
}
/** How far the inside of the Mountain is in effect: fire-lit smoke, everything lit from below. */
float params_mount_doom(sampler2D params) {
    return params_grade_style(params) == GRADE_MOUNT_DOOM ? params_get(params, SMOOTH_GRADE_AMOUNT) : 0.0;
}
/** 1 in the eastern wastes (dust and dead land), 0 on the ash plain around the Mountain, crossfading between. */
float params_mordor_wastes(sampler2D params) {
    int style = params_grade_style(params);
    return style == GRADE_MORDOR_EAST ? 1.0 : (style == GRADE_MORDOR ? params_get(params, SMOOTH_VARIANT) : 0.0);
}
// set by region_look(): the landmark of the region in effect, in world X/Z, when the server sent one
vec2 paramsLandmark = vec2(0.0);
bool paramsHasLandmark = false;

/** The region's landmark from the server if it sent one, otherwise the given fallback (a constant in the look). */
vec2 params_landmark_or(vec2 fallback) {
    return paramsHasLandmark ? paramsLandmark : fallback;
}

void params_load_landmark(sampler2D params) {
    float x = params_get(params, SMOOTH_LANDMARK_X) * 65535.0;
    float z = params_get(params, SMOOTH_LANDMARK_Z) * 65535.0;
    paramsHasLandmark = x > 0.5 && z > 0.5;
    paramsLandmark = vec2(round(x), round(z)) - 32768.0;
}

/** Everything a region look needs to know about where the player is, smoothed in time and blended at borders. */
struct RegionLook {
    int style;        // GRADE_* of the look in effect (only one at a time; borders between looks fade through none)
    float amount;     // 0 to 1: how far the look is in effect, already including the fade at the region's border
    float variant;    // 0 to 1: which member of the look's family, crossfading as you walk from one into the next
    float wind;       // 0 to 1: how windy the region is (0 is the world's normal wind)
    float extra;      // 0 to 1: free for the look to use; faded with amount
    float ceiling;    // 0 to 1: how hard the ceiling falls away into black (flags bits 4-7); faded with amount
    float fogDensity; // the region fog's density (0 to 1), faded with amount
    vec3 fogColor;    // the region fog's colour
    float seconds;    // game time in seconds; wraps every 20 minutes, so keep animations periodic or slow
};

RegionLook region_look(sampler2D params) {
    RegionLook look;
    look.style = params_grade_style(params);
    look.amount = params_get(params, SMOOTH_GRADE_AMOUNT);
    look.variant = params_get(params, SMOOTH_VARIANT);
    look.wind = params_get(params, SMOOTH_WIND);
    look.extra = params_get(params, SMOOTH_EXTRA);
    look.ceiling = params_get(params, SMOOTH_CEILING);
    look.fogDensity = params_get(params, SMOOTH_FOG_DENSITY);
    look.fogColor = params_fog_color(params);
    look.seconds = GameTime * 1200.0;
    params_load_landmark(params);
    return look;
}

/** The look's amount when the look in effect is `style`, otherwise 0. */
float region_amount(RegionLook look, int style) {
    return look.style == style ? look.amount : 0.0;
}

vec3 params_emitter_offset(float x, float y, float z) {
    return (vec3(x, y, z) * 2.0 - 1.0) * 64.0;
}

#endif
