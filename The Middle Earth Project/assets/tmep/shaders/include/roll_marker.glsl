#ifndef TMEP_ROLL_MARKER_GLSL
#define TMEP_ROLL_MARKER_GLSL

const float ROLL_MARKER_TINT = 62.0;
const float ROLL_ZOOM_TINT = 63.0;
const float ROLL_EASE_TINT = 64.0;
const float VENOM_TINT = 65.0;
const vec3 ROLL_SPRITE_SIGNATURE = vec3(173.0, 41.0, 229.0);
const float ROLL_MARKER_SLOT = 71.0;
const float ROLL_MARKER_SLOTS = 73.0;
const float ROLL_STRIP_WIDTH = 0.125;
const float ROLL_STRIP_HEIGHT = 0.006;
const float ROLL_LIMIT_DEGREES = 180.0;
const float ROLL_SIGNATURE = 181.0;
const float ROLL_ZOOM_SIGNATURE = 182.0;
const float ROLL_EASE_SIGNATURE = 183.0;
const float VENOM_SIGNATURE = 184.0;
const float ROLL_MARKER_ROWS = 4.0;
const float ROLL_TURN_STEPS = 4096.0;
const float ROLL_ZOOM_SENT_STEPS = 10000.0;
const float ROLL_ZOOM_STEPS = 1000.0;
const float ROLL_ZOOM_RANGE = 8.0;

bool roll_marker_tint(vec4 color) {
    return round(color.r * 255.0) == ROLL_MARKER_TINT;
}

bool roll_zoom_tint(vec4 color) {
    return round(color.r * 255.0) == ROLL_ZOOM_TINT;
}

bool roll_ease_tint(vec4 color) {
    return round(color.r * 255.0) == ROLL_EASE_TINT;
}

bool venom_tint(vec4 color) {
    return round(color.r * 255.0) == VENOM_TINT;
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

float roll_zoom_value(float raw) {
    return raw / ROLL_ZOOM_SENT_STEPS;
}

float roll_ease_value(float raw) {
    return clamp(raw / ROLL_ZOOM_SENT_STEPS, 0.0, 1.0);
}

float venom_value(float raw) {
    return clamp((raw - 1.0) / ROLL_ZOOM_SENT_STEPS, 0.0, 1.0);
}

vec4 roll_marker_position(vec2 corner, float row) {
    float u = (ROLL_MARKER_SLOT + corner.x) / ROLL_MARKER_SLOTS;
    return vec4(vec2(u * ROLL_STRIP_WIDTH, (row + corner.y) / ROLL_MARKER_ROWS * ROLL_STRIP_HEIGHT) * 2.0 - 1.0, 0.9999, 1.0);
}

ivec2 roll_row_pixel(ivec2 size, float row) {
    float x = (ROLL_MARKER_SLOT + 0.5) / ROLL_MARKER_SLOTS * ROLL_STRIP_WIDTH * float(size.x);
    float y = (row + 0.5) / ROLL_MARKER_ROWS * ROLL_STRIP_HEIGHT * float(size.y);
    return ivec2(x, y);
}

ivec2 roll_marker_pixel(ivec2 size) {
    return roll_row_pixel(size, 0.0);
}

ivec2 roll_zoom_pixel(ivec2 size) {
    return roll_row_pixel(size, 1.0);
}

ivec2 roll_ease_pixel(ivec2 size) {
    return roll_row_pixel(size, 2.0);
}

ivec2 venom_pixel(ivec2 size) {
    return roll_row_pixel(size, 3.0);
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

vec3 roll_steps_encode(float signature, float steps) {
    float high = floor(steps / 16.0);
    float low = steps - high * 16.0;
    return vec3(signature, high, low * 16.0 + roll_marker_check(high, low)) / 255.0;
}

bool roll_steps_decode(vec3 color, float signature, out float steps) {
    vec3 bytes = round(color * 255.0);
    float high = bytes.g;
    float low = floor(bytes.b / 16.0);
    float check = bytes.b - low * 16.0;
    steps = high * 16.0 + low;
    return bytes.r == signature && check == roll_marker_check(high, low);
}

vec3 roll_marker_encode(float degrees) {
    return roll_steps_encode(ROLL_SIGNATURE, mod(round(fract(degrees / 360.0) * ROLL_TURN_STEPS), ROLL_TURN_STEPS));
}

bool roll_marker_decode(vec3 color, out float degrees) {
    float steps;
    bool valid = roll_steps_decode(color, ROLL_SIGNATURE, steps);
    degrees = roll_wrap_degrees(steps / ROLL_TURN_STEPS * 360.0);
    return valid;
}

vec3 roll_zoom_encode(float zoom) {
    return roll_steps_encode(ROLL_ZOOM_SIGNATURE, clamp(round((zoom - 1.0) * ROLL_ZOOM_STEPS), 0.0, ROLL_TURN_STEPS - 1.0));
}

bool roll_zoom_decode(vec3 color, out float zoom) {
    float steps;
    bool valid = roll_steps_decode(color, ROLL_ZOOM_SIGNATURE, steps);
    zoom = 1.0 + steps / ROLL_ZOOM_STEPS;
    return valid;
}

vec3 roll_ease_encode(float ease) {
    return roll_steps_encode(ROLL_EASE_SIGNATURE, clamp(round(ease * (ROLL_TURN_STEPS - 1.0)), 0.0, ROLL_TURN_STEPS - 1.0));
}

bool roll_ease_decode(vec3 color, out float ease) {
    float steps;
    bool valid = roll_steps_decode(color, ROLL_EASE_SIGNATURE, steps);
    ease = steps / (ROLL_TURN_STEPS - 1.0);
    return valid;
}

vec3 venom_encode(float venom) {
    return roll_steps_encode(VENOM_SIGNATURE, clamp(round(venom * (ROLL_TURN_STEPS - 1.0)), 0.0, ROLL_TURN_STEPS - 1.0));
}

bool venom_decode(vec3 color, out float venom) {
    float steps;
    bool valid = roll_steps_decode(color, VENOM_SIGNATURE, steps);
    venom = steps / (ROLL_TURN_STEPS - 1.0);
    return valid;
}

float roll_cover(float degrees, float aspect) {
    float angle = radians(degrees);
    return abs(cos(angle)) + max(aspect, 1.0 / aspect) * abs(sin(angle));
}

bool roll_marker_keep(sampler2D source, ivec2 pixel, out vec3 marker) {
    marker = vec3(0.0);
    ivec2 size = textureSize(source, 0);
    bool rollRow = pixel == roll_marker_pixel(size);
    bool zoomRow = pixel == roll_zoom_pixel(size);
    bool easeRow = pixel == roll_ease_pixel(size);
    if (!rollRow && !zoomRow && !easeRow && pixel != venom_pixel(size)) {
        return false;
    }
    marker = texelFetch(source, pixel, 0).rgb;
    float value;
    return rollRow ? roll_marker_decode(marker, value) : zoomRow ? roll_zoom_decode(marker, value) : easeRow ? roll_ease_decode(marker, value) : venom_decode(marker, value);
}

#endif
