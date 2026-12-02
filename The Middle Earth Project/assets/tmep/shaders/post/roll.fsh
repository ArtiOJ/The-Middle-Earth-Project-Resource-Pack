#version 330
#extension GL_ARB_separate_shader_objects : require

#include <tmep:precision.glsl>
#include <tmep:roll_marker.glsl>

uniform sampler2D InSampler;
uniform sampler2D StateSampler;

layout(location = 0) in vec2 texCoord;

layout(std140) uniform RollConfig {
    vec4 Uncovered;
    vec4 Sharpen;
};

layout(location = 0) out vec4 fragColor;

vec3 scene(vec2 uv, vec2 size) {
    vec2 texel = 0.5 / size;
    uv = clamp(uv, texel, 1.0 - texel);
    if (roll_marker_covers(uv * size, size)) {
        uv.y = (ROLL_STRIP_HEIGHT * size.y + 2.5) / size.y;
    }
    return texture(InSampler, uv).rgb;
}

void main() {
    vec2 size = vec2(textureSize(InSampler, 0));
    float aspect = size.x / size.y;
    vec4 stateTexel = texelFetch(StateSampler, ivec2(0, 0), 0);
    float roll = stateTexel.a > 0.5 ? roll_wrap_degrees(precise_decode(stateTexel) * 360.0) : 0.0;
    vec4 zoomTexel = texelFetch(StateSampler, ivec2(2, 0), 0);
    float stored = zoomTexel.a > 0.5 ? precise_decode(zoomTexel) * ROLL_ZOOM_RANGE : 0.0;
    float zoom = stored > 0.5 ? stored : roll_cover(roll, aspect);
    if (abs(roll) < 0.01 && abs(zoom - 1.0) < 0.0005) {
        ivec2 pixel = ivec2(gl_FragCoord.xy);
        if (roll_marker_covers(gl_FragCoord.xy, size)) {
            pixel.y = int(ROLL_STRIP_HEIGHT * size.y) + 2;
        }
        fragColor = vec4(texelFetch(InSampler, pixel, 0).rgb, 1.0);
        return;
    }
    float angle = radians(roll);
    float c = cos(angle);
    float s = sin(angle);
    vec2 p = (texCoord - 0.5) * vec2(aspect, 1.0) / zoom;
    vec2 q = vec2(c * p.x + s * p.y, c * p.y - s * p.x);
    vec2 uv = q / vec2(aspect, 1.0) + 0.5;
    vec2 stepX = vec2(c, -s) / (zoom * size);
    vec2 stepY = vec2(s, c) / (zoom * size);
    vec3 color = scene(uv, size);
    float amount = min(max(Sharpen.x, 0.0) + max(Sharpen.y, 0.0) * (zoom - 1.0), max(Sharpen.z, 0.0));
    if (amount > 0.001) {
        vec3 west = scene(uv - stepX, size);
        vec3 east = scene(uv + stepX, size);
        vec3 south = scene(uv - stepY, size);
        vec3 north = scene(uv + stepY, size);
        vec3 low = min(color, min(min(west, east), min(south, north)));
        vec3 high = max(color, max(max(west, east), max(south, north)));
        color = clamp(color + amount * (color - 0.25 * (west + east + south + north)), low, high);
    }
    vec2 edge = abs(q) - vec2(aspect, 1.0) * 0.5;
    float outside = length(max(edge, 0.0)) + min(max(edge.x, edge.y), 0.0);
    float fill = clamp(Uncovered.x, 0.0, 1.0) * smoothstep(-max(Uncovered.z, 0.0), max(Uncovered.y, 1e-4), outside);
    fragColor = vec4(color * (1.0 - fill), 1.0);
}
