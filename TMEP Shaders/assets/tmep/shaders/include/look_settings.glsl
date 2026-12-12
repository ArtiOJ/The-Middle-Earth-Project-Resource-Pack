#ifndef TMEP_LOOK_SETTINGS_GLSL
#define TMEP_LOOK_SETTINGS_GLSL
// Region look switches, kept apart from settings.glsl so a look pack (e.g. TMEP Mordor Demo, which replaces only
// this file) stacks with any quality level.
// The Mordor look: a smoke lid instead of a sky, the sun a dim red disc, the Mountain's glow on the underside of
// the smoke. 0 keeps the old region effect (red sky tint). The Mountain's position lights the smoke from there
// (the server's landmark for the region takes over from these when it sends one).
#define MORDOR_LOOK 1
#define MORDOR_MOUNTAIN_X 4245.0
#define MORDOR_MOUNTAIN_Z 1264.0
#define MORDOR_MOUNTAIN_Y 349.0

#endif
