#ifndef TMEP_ROLL_MARKER_GLSL
#define TMEP_ROLL_MARKER_GLSL

const float ROLL_MARKER_TINT = 62.0;
const vec3 ROLL_SPRITE_SIGNATURE = vec3(173.0, 41.0, 229.0);
const float ROLL_MARKER_SLOT = 71.0;
const float ROLL_MARKER_SLOTS = 73.0;
const float ROLL_STRIP_WIDTH = 0.125;
const float ROLL_STRIP_HEIGHT = 0.006;
const float ROLL_LIMIT_DEGREES = 180.0;
const float ROLL_SIGNATURE = 181.0;
const float ROLL_TURN_STEPS = 4096.0;

bool roll_marker_tint(vec4 color) {
    return round(color.r * 255.0) == ROLL_MARKER_TINT;
}

float roll_marker_raw(vec4 color) {
    vec3 bytes = round(color.rgb * 255.0);
    return bytes.g * 256.0 + bytes.b;
}

float roll_wrap_degrees(float degrees) {
    return degrees - 360.0 * floor((degrees + 180.0) / 360.0);
}

float roll_marker_degrees(float raw) {
    float value = raw >= 32768.0 ? raw - 65536.0 : raw;
    return roll_wrap_degrees(value / 100.0);
}

vec4 roll_marker_position(vec2 corner) {
    float u = (ROLL_MARKER_SLOT + corner.x) / ROLL_MARKER_SLOTS;
    return vec4(vec2(u * ROLL_STRIP_WIDTH, corner.y * ROLL_STRIP_HEIGHT) * 2.0 - 1.0, 0.9999, 1.0);
}

ivec2 roll_marker_pixel(ivec2 size) {
    float x = (ROLL_MARKER_SLOT + 0.5) / ROLL_MARKER_SLOTS * ROLL_STRIP_WIDTH * float(size.x);
    float y = 0.5 * ROLL_STRIP_HEIGHT * float(size.y);
    return ivec2(x, y);
}

bool roll_marker_covers(vec2 pixel, vec2 size) {
    float left = ROLL_MARKER_SLOT / ROLL_MARKER_SLOTS * ROLL_STRIP_WIDTH * size.x - 1.0;
    float right = (ROLL_MARKER_SLOT + 1.0) / ROLL_MARKER_SLOTS * ROLL_STRIP_WIDTH * size.x + 1.0;
    return pixel.x >= left && pixel.x <= right && pixel.y <= ROLL_STRIP_HEIGHT * size.y + 1.0;
}

bool roll_strip_covers(vec2 pixel, vec2 size) {
    return pixel.x < ROLL_STRIP_WIDTH * size.x + 1.0 && pixel.y < ROLL_STRIP_HEIGHT * size.y + 1.0;
}

float roll_marker_check(float high, float low) {
    return mod(high + low * 7.0 + 5.0, 16.0);
}

vec3 roll_marker_encode(float degrees) {
    float steps = mod(round(fract(degrees / 360.0) * ROLL_TURN_STEPS), ROLL_TURN_STEPS);
    float high = floor(steps / 16.0);
    float low = steps - high * 16.0;
    return vec3(ROLL_SIGNATURE, high, low * 16.0 + roll_marker_check(high, low)) / 255.0;
}

bool roll_marker_decode(vec3 color, out float degrees) {
    vec3 bytes = round(color * 255.0);
    float high = bytes.g;
    float low = floor(bytes.b / 16.0);
    float check = bytes.b - low * 16.0;
    float steps = high * 16.0 + low;
    degrees = roll_wrap_degrees(steps / ROLL_TURN_STEPS * 360.0);
    return bytes.r == ROLL_SIGNATURE && check == roll_marker_check(high, low);
}

#endif
