/* SPDX-License-Identifier: Apache-2.0 */
#ifndef FONT_VEC_FT_OUTLINE_H
#define FONT_VEC_FT_OUTLINE_H

#include <stddef.h>
#include <stdint.h>

#include <font_vec_seg.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * FreeType / LVGL outline event types (numeric values match
 * lv_freetype_outline_type_t). No LV_USE_FREETYPE dependency.
 */
typedef enum {
	FONT_VEC_FT_OUTLINE_END = 0,
	FONT_VEC_FT_OUTLINE_MOVE_TO = 1,
	FONT_VEC_FT_OUTLINE_LINE_TO = 2,
	FONT_VEC_FT_OUTLINE_CUBIC_TO = 3,
	FONT_VEC_FT_OUTLINE_CONIC_TO = 4,
} font_vec_ft_outline_type_t;

/** F26.6 vector (same units as FT_Outline_Decompose / LVGL FT events). */
typedef struct {
	int32_t x;
	int32_t y;
} font_vec_ft_outline_vec_t;

typedef struct {
	font_vec_ft_outline_type_t type;
	font_vec_ft_outline_vec_t to;
	font_vec_ft_outline_vec_t control1;
	font_vec_ft_outline_vec_t control2;
} font_vec_ft_outline_event_t;

typedef struct {
	uint32_t dst_w;
	uint32_t dst_h;
	/** Inset padding in destination pixels (applied on all sides). */
	uint32_t margin;
	/** Non-zero: flip Y (FreeType Y-up → raster Y-down). */
	int flip_y;
} font_vec_ft_outline_xform_t;

/**
 * LVGL FreeType metric placement into a glyph box mask [0..box_w)×[0..box_h).
 * scale_f26 = lv_freetype_outline_get_scale(font) = (size<<6)/ref_size.
 * ofs_x / ofs_y / box_h match lv_font_glyph_dsc_t.
 */
typedef struct {
	uint32_t box_w;
	uint32_t box_h;
	uint32_t scale_f26;
	int32_t ofs_x;
	int32_t ofs_y;
} font_vec_ft_outline_metrics_t;

/** Growable F26.6 event list used as lv_freetype outline cache object. */
typedef struct {
	font_vec_ft_outline_event_t *ev;
	unsigned n;
	unsigned cap;
} font_vec_ft_outline_path_t;

font_vec_ft_outline_path_t *font_vec_ft_outline_path_create(unsigned cap_hint);
void font_vec_ft_outline_path_destroy(font_vec_ft_outline_path_t *path);
int font_vec_ft_outline_path_append(font_vec_ft_outline_path_t *path,
				    const font_vec_ft_outline_event_t *ev);

/**
 * Convert FT outline events to absolute Q8.8 font_vec segments.
 * Emits CLOSE before a new MOVE when a subpath is open, and CLOSE+END on END.
 *
 * @return 0 on success, -EINVAL / -ENOMEM on error.
 */
int font_vec_ft_outline_to_segs(const font_vec_ft_outline_event_t *ev,
				unsigned ev_n, font_vec_seg_t *segs,
				unsigned max_segs,
				const font_vec_ft_outline_xform_t *xf,
				unsigned *out_seg_n);

/**
 * Convert using LVGL FT metrics (scale + ofs into box). Prefer this for
 * LETTER draw into letter_coords.
 */
int font_vec_ft_outline_to_segs_metrics(const font_vec_ft_outline_event_t *ev,
					unsigned ev_n, font_vec_seg_t *segs,
					unsigned max_segs,
					const font_vec_ft_outline_metrics_t *m,
					unsigned *out_seg_n);

/**
 * NotoSansSC-Regular 'A' @ ref_size=128 (LVGL test_freetype_outline.c),
 * fitted into w×h with a 2px margin and Y flip.
 *
 * @return segment count, or 0 on failure.
 */
unsigned font_vec_glyph_A_build_segs(font_vec_seg_t *segs, unsigned max_segs,
				     uint32_t w, uint32_t h);

#ifdef __cplusplus
}
#endif

#endif /* FONT_VEC_FT_OUTLINE_H */
