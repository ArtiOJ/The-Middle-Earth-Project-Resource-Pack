#version 330
#extension GL_ARB_separate_shader_objects : require

#include <tmep:precision.glsl>
#include <tmep:roll_marker.glsl>

uniform sampler2D InSampler;
uniform sampler2D StateSampler;

layout(location = 0) in vec2 texCoord;

layout(std140) uniform RollConfig {
    vec4 Corners;
};

layout(location = 0) out vec4 fragColor;

vec3 scene(vec2 uv, vec2 size) {
    if (roll_marker_covers(uv * size, size)) {
        uv.y = (ROLL_STRIP_HEIGHT * size.y + 2.5) / size.y;
    }
    return texture(InSampler, uv).rgb;
}

void main() {
    vec2 size = vec2(textureSize(InSampler, 0));
    vec4 stateTexel = texelFetch(StateSampler, ivec2(0, 0), 0);
    float roll = stateTexel.a > 0.5 ? (precise_decode(stateTexel) * 2.0 - 1.0) * ROLL_LIMIT_DEGREES : 0.0;
    if (abs(roll) < 0.01) {
        ivec2 pixel = ivec2(gl_FragCoord.xy);
        if (roll_marker_covers(gl_FragCoord.xy, size)) {
            pixel.y = int(ROLL_STRIP_HEIGHT * size.y) + 2;
        }
        fragColor = vec4(texelFetch(InSampler, pixel, 0).rgb, 1.0);
        return;
    }
    float aspect = size.x / size.y;
    vec2 extent = vec2(aspect, 1.0) * 0.5;
    float angle = radians(roll);
    float c = cos(angle);
    float s = sin(angle);
    float cover = c + max(aspect, 1.0 / aspect) * abs(s);
    float zoom = min(cover, 1.0 + max(Corners.x, 0.0));
    vec2 p = (texCoord - 0.5) * vec2(aspect, 1.0) / zoom;
    vec2 q = vec2(c * p.x + s * p.y, c * p.y - s * p.x);
    vec2 uv = q / vec2(aspect, 1.0) + 0.5;
    vec2 texel = 0.5 / size;
    vec3 color = scene(clamp(uv, texel, 1.0 - texel), size);
    vec2 edge = abs(q) - extent;
    float outside = length(max(edge, 0.0)) + min(max(edge.x, edge.y), 0.0);
    float fill = clamp(Corners.y, 0.0, 1.0) * smoothstep(-max(Corners.w, 0.0), max(Corners.z, 1e-4), outside);
    fragColor = vec4(color * (1.0 - fill), 1.0);
}
