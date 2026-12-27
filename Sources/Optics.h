#include <stdint.h>
void warpLens(const uint8_t *src, int sw, int sh, int srcStride,
              uint8_t *dst, int dw, int dh, int dstStride, float cx, float cy,
              float corner, float lift, float velocity);
