/* WP3D / AuraCore — host/DDR buffer layouts (D0+) */
#ifndef WP3D_TYPES_H
#define WP3D_TYPES_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Q8.8 world/view position (software may pre-transform). */
typedef struct wp3d_vertex {
	int16_t x;
	int16_t y;
	int16_t z;
	int16_t pad;
} wp3d_vertex_t;

/* Packed edge: low 16 = i, high 16 = j */
typedef uint32_t wp3d_edge_t;

#define WP3D_EDGE_PACK(i, j) \
	((uint32_t)(((uint32_t)(uint16_t)(j) << 16) | (uint16_t)(i)))

typedef struct wp3d_particle {
	int16_t x;
	int16_t y;
	int16_t z;
	uint8_t life; /* 0 = dead */
	uint8_t size_seed; /* [3:0]=size 1..8, [7:4]=seed */
} wp3d_particle_t;

#ifdef __cplusplus
}
#endif

#endif /* WP3D_TYPES_H */
