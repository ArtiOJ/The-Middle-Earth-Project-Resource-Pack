#version 330
#extension GL_ARB_separate_shader_objects : require

uniform sampler2D InSampler;
uniform sampler2D PreviousCameraSampler;

#include <tmep:camera_quad_write.glsl>

layout(location = 20) flat out vec4 previousCamera[4];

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
    mat4 reproject = previousMatrix(16) * mat4(mat3(previousMatrix(0)));
    previousCamera[0] = vec4(reproject[0][0], reproject[1][0], reproject[2][0], valid ? 1.0 : 0.0);
    previousCamera[1] = vec4(reproject[0][1], reproject[1][1], reproject[2][1], 0.0);
    previousCamera[2] = vec4(reproject[0][3], reproject[1][3], reproject[2][3], 0.0);
    previousCamera[3] = vec4(previousSlot(CAMERA_DATA_SLOTS), previousSlot(CAMERA_DATA_SLOTS + 1), previousSlot(CAMERA_DATA_SLOTS + 2), 0.0);
}
