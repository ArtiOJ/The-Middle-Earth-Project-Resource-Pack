#version 330
#extension GL_ARB_separate_shader_objects : require

uniform sampler2D InSampler;
uniform sampler2D PreviousCameraSampler;

#include <tmep:camera_quad_write.glsl>

// last frame's view-projection in [0..3]; in [4] how far the camera has moved since (xyz) and whether any of it is valid (w)
layout(location = 20) flat out vec4 previousCamera[5];

float previousSlot(int slot) {
    return camera_data_decode(texelFetch(PreviousCameraSampler, ivec2(slot, 0), 0).rgb);
}

mat4 previousMatrix(int base) {
    mat4 m;
    for (int c = 0; c < 4; c++) {
        for (int r = 0; r < 4; r++) {
            m[c][r] = previousSlot(base + c * 4 + r);
        }
    }
    return m;
}

void main() {
    camera_quad_main(InSampler);
    bool valid = abs(previousSlot(CAMERA_DATA_MAGIC_SLOT) - CAMERA_DATA_MAGIC) < 0.25;
    mat4 viewProjection = previousMatrix(16) * previousMatrix(0);
    for (int i = 0; i < 4; i++) {
        previousCamera[i] = viewProjection[i];
    }
    vec3 previousBlock = vec3(previousSlot(CAMERA_DATA_SLOTS + 3), previousSlot(CAMERA_DATA_SLOTS + 4), previousSlot(CAMERA_DATA_SLOTS + 5));
    vec3 previousOffset = vec3(previousSlot(CAMERA_DATA_SLOTS + 6), previousSlot(CAMERA_DATA_SLOTS + 7), previousSlot(CAMERA_DATA_SLOTS + 8));
    vec3 block = mod(vec3(CameraBlockPos), 1024.0);
    vec3 moved = mod(block - previousBlock + 512.0, 1024.0) - 512.0 - (CameraOffset - previousOffset);
    previousCamera[4] = vec4(moved, valid ? 1.0 : 0.0);
}
