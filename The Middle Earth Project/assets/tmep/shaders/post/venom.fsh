#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:globals.glsl>
#include <tmep:precision.glsl>

#include <tmep:roll_marker.glsl>

uniform sampler2D InSampler;
uniform sampler2D DepthSampler;
uniform sampler2D StateSampler;

layout(location = 0) in vec2 texCoord;

layout(std140) uniform VenomConfig {
    vec4 Murk;
    vec4 MurkColor;
    vec4 Sick;
    vec4 Smear;
};

layout(location = 0) out vec4 fragColor;

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);
const float BREATH = 6.2831853 / 1200.0 * 360.0;
const float SWAY = 6.2831853 / 1200.0 * 150.0;

float pulse(float seconds) {
    return 0.5 + 0.32 * sin(seconds * BREATH) + 0.18 * sin(seconds * BREATH * 0.61 + 1.3);
}

float linearDistance(vec2 uv) {
    float depth = texture(DepthSampler, uv).r;
    return depth > 0.0 ? 0.05 / depth : 1e4;
}

vec2 slip(float amount, float seconds, float breath, float phase) {
    float a = seconds * SWAY + phase;
    return vec2(sin(a), cos(a * 0.8 + 0.5)) * Smear.x * amount * (0.6 + 0.4 * breath);
}

vec3 murk(vec3 color, float amount, float dist, float breath) {
    float density = amount * mix(Murk.x, Murk.y, breath);
    return mix(color, MurkColor.rgb, (1.0 - exp(-dist * density)) * Murk.z);
}

vec3 seen(vec2 uv, float amount, float breath) {
    return murk(texture(InSampler, uv).rgb, amount, linearDistance(uv), breath);
}

void main() {
    vec3 rollMarker;
    if (roll_marker_keep(InSampler, ivec2(gl_FragCoord.xy), rollMarker)) {
        fragColor = vec4(rollMarker, 1.0);
        return;
    }

    vec4 stateTexel = texelFetch(StateSampler, ivec2(0), 0);
    float amount = stateTexel.a > 0.5 ? smoothstep(0.0, 1.0, precise_decode(stateTexel)) : 0.0;
    if (amount < 0.001) {
        fragColor = vec4(texelFetch(InSampler, ivec2(gl_FragCoord.xy), 0).rgb, 1.0);
        return;
    }
    float seconds = GameTime * 1200.0;
    float breath = pulse(seconds);

    vec3 color = seen(texCoord, amount, breath);
    vec3 smearA = seen(texCoord + slip(amount, seconds, breath, 0.0), amount, breath);
    vec3 smearB = seen(texCoord - slip(amount, seconds, breath, 2.1), amount, breath);
    color = mix(color, (color + smearA + smearB) / 3.0, amount * Smear.y);

    float luma = dot(color, LUMA);
    vec3 sick = mix(vec3(luma), color, 0.5) * Sick.rgb;
    sick += vec3(0.012, 0.016, 0.006) * (1.0 - smoothstep(0.0, 0.35, luma));
    color = mix(color, sick, amount * (Sick.w + 0.2 * breath));
    color *= 1.0 - Smear.z * amount * breath;

    fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
