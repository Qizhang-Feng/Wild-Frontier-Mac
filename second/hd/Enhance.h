#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct {uint32_t rgba, corners, type, ink;} Pixel;
typedef struct {int glyphs, tiles, detailed, flags;} Counts;
int hdPrepare(uint8_t *atlas);
Counts hdAnalyze(const uint32_t *src,Pixel *out,int mode);
#ifdef __cplusplus
}
#endif
