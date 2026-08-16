/* Outline segment format — ZU15EG_FontVector_IP_Design §8 */
#ifndef FONT_VEC_SEG_H
#define FONT_VEC_SEG_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FONT_VEC_OP_MOVE   0u
#define FONT_VEC_OP_LINE   1u
#define FONT_VEC_OP_QUAD   2u
#define FONT_VEC_OP_CUBIC  3u
#define FONT_VEC_OP_CLOSE  4u
#define FONT_VEC_OP_END    5u

#define FONT_VEC_SEG_FLAG_ABS (1u << 0)

typedef struct __attribute__((packed)) {
	uint8_t op;
	uint8_t flags;
	int16_t x0, y0;
	int16_t x1, y1;
	int16_t x2, y2;
	uint16_t reserved;
} font_vec_seg_t;

#ifdef __cplusplus
}
#endif

#endif /* FONT_VEC_SEG_H */
