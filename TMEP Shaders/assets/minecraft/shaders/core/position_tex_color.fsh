#version 330
#extension GL_ARB_separate_shader_objects : require

// Can't moj_import in things used during startup, when resource packs don't exist.
// This is a copy of dynamicimports.glsl
layout(std140) uniform DynamicTransforms {
    mat4 ModelViewMat;
    mat4 TextureMat;
    vec4 ColorModulator;
    vec3 ModelOffset;
};

uniform sampler2D Sampler0;

layout(location = 0) in vec2 texCoord0;
layout(location = 1) in vec4 vertexColor;
layout(location = 2) in vec2 screenPosition;

layout(location = 0) out vec4 fragColor;

// TMEP: the shader pack's camera data is a thin strip along the bottom-left of the screen (camera_data.glsl:
// 10% wide, 0.6% high). The burning overlay is drawn over the bottom of the screen with this shader, and covering
// the strip lost the camera, so while the player burned the sky and lighting switched off. Fire's texture carries
// the pack's "hot" mark (tools/mark_emissive.py), so its pixels skip the strip; nothing else is affected.
uint markerCode(vec3 color, ivec2 texel) {
    uvec3 bits = uvec3(color * 255.0 + 0.5) & uvec3(7u);
    uint x = uint(texel.x & 15);
    uint y = uint(texel.y & 15);
    return (bits.r | (bits.g << 3u) | (bits.b << 6u)) ^ ((x * 37u + y * 101u + x * y * 29u) & 511u);
}

bool hotTexel() {
    ivec2 texel = ivec2(texCoord0 * vec2(textureSize(Sampler0, 0)));
    uint a = markerCode(texelFetch(Sampler0, texel, 0).rgb, texel);
    uint b = markerCode(texelFetch(Sampler0, texel ^ ivec2(1, 0), 0).rgb, texel ^ ivec2(1, 0));
    return a == b && a == 344u;
}

void main() {
    vec4 color = texture(Sampler0, texCoord0) * vertexColor;
    if (color.a == 0.0) {
        discard;
    }
    // (the overlay is also drawn at 0.9 opacity, which catches its darker flame pixels that carry no mark)
    if (screenPosition.x < -0.79 && screenPosition.y < -0.985 && (hotTexel() || abs(vertexColor.a - 0.9) < 0.006)) {
        discard;
    }
    fragColor = color * ColorModulator;
}
