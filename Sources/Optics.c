#include "Optics.h"
#include <math.h>
#include <simd/simd.h>

// Both buffers are premultiplied RGBA in top-to-bottom scan order.
// Map the small moving lens back into the original strip (never a previous frame).
static inline simd_float4 pixel(const uint8_t *p) {
    simd_uchar4 color;
    __builtin_memcpy(&color, p, 4);
    return __builtin_convertvector(color, simd_float4);
}
void warpLens(const uint8_t *src, int sw, int sh, int srcStride,
              uint8_t *dst, int dw, int dh, int dstStride, float cx, float cy,
              float corner, float lift, float velocity) {
    float rx = dw * 0.5f, ry = dh * 0.5f;
    float r = fminf(corner, fminf(rx,ry));
    float band = fminf(ry * 0.76f, r * 0.93f);
    if (sw < 2 || sh < 2 || band < 1) return;
    for (int y = 0; y < dh; ++y) {
        float v = y + 0.5f - ry;
        for (int x = 0; x < dw; ++x) {
            float u = x + 0.5f - rx;
            // Normal of a rounded rectangle. Higher slope through the bevel
            // pulls the substrate inward more strongly than the optical center.
            float dx = fmaxf(0, fabsf(u) - rx + r);
            float dy = fmaxf(0, fabsf(v) - ry + r);
            float len = sqrtf(dx*dx + dy*dy);
            float depth = r - len;
            float t = fminf(1, fmaxf(0, 1 - depth/band));
            float offset = (0.035f + 0.355f * lift) * band * t*t / fmaxf(1, len);
            float mag = 1 - 0.147f * lift;
            float sx = cx - 0.5f + u * mag - copysignf(dx * offset, u)
                       - velocity * lift * ry * 0.082f * (1 - t);
            float sy = cy - 0.5f + v * mag - copysignf(dy * offset, v);
            sx = fminf(sw-1.001f, fmaxf(0,sx));
            sy = fminf(sh-1.001f, fmaxf(0,sy));
            int ix = (int)sx, iy = (int)sy;
            const uint8_t *a = src + iy*srcStride + ix*4;
            const uint8_t *b = a + srcStride;
            float fx = sx - ix, fy = sy - iy;
            simd_float4 rgba = (pixel(a)*(1-fx) + pixel(a+4)*fx)*(1-fy)
                            + (pixel(b)*(1-fx) + pixel(b+4)*fx)*fy;
            simd_uchar4 out = __builtin_convertvector(rgba + 0.5f, simd_uchar4);
            __builtin_memcpy(dst + y*dstStride + x*4, &out, 4);
        }
    }
}
