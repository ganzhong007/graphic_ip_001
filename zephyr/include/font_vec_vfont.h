/* SPDX-License-Identifier: Apache-2.0 */
#ifndef FONT_VEC_VFONT_H
#define FONT_VEC_VFONT_H

/**
 * P2b LVGL draw-unit shaped bridge (no LVGL dependency).
 * When LVGL 9 is available, map evaluate_cb/dispatch_cb onto lv_draw_unit_t.
 */

#include <stdint.h>
#include <zephyr/device.h>
#include <zephyr/kernel.h>

#include <font_vec_seg.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FONT_VEC_VFONT_TASK_LETTER 1

struct font_vec_vfont_task {
	int type;
	int32_t x;
	int32_t y;
	uint16_t color_rgb565;
	const font_vec_seg_t *segs;
	uint32_t seg_count;
	uint32_t glyph_w;
	uint32_t glyph_h;
	uint32_t aa_mode;
	uint32_t opa;
	uint32_t flat_tol;
	/* Scratch A8 mask (caller-owned, size >= glyph_w*glyph_h). */
	uint8_t *mask_a8;
};

struct font_vec_vfont_unit;

typedef int (*font_vec_vfont_evaluate_cb_t)(struct font_vec_vfont_unit *unit,
					    const struct font_vec_vfont_task *task);
typedef int (*font_vec_vfont_dispatch_cb_t)(struct font_vec_vfont_unit *unit,
					    struct font_vec_vfont_task *task);

struct font_vec_vfont_unit {
	const char *name;
	int32_t idx;
	font_vec_vfont_evaluate_cb_t evaluate_cb;
	font_vec_vfont_dispatch_cb_t dispatch_cb;
	const struct device *dev;
	uint16_t *fb_rgb565;
	uint32_t fb_w;
	uint32_t fb_h;
	uint32_t fb_stride_px;
	int last_pref;
};

/** Register default evaluate/dispatch (LETTER → IP A8 + soft blend). */
int font_vec_vfont_unit_init(struct font_vec_vfont_unit *unit,
			     const struct device *dev, uint16_t *fb_rgb565,
			     uint32_t fb_w, uint32_t fb_h, uint32_t fb_stride_px);

/**
 * Evaluate then dispatch one task (sync). Returns 0 on success.
 * Mirrors LVGL: evaluate sets preference; dispatch runs if preferred.
 */
int font_vec_vfont_run_task(struct font_vec_vfont_unit *unit,
			    struct font_vec_vfont_task *task);

#ifdef __cplusplus
}
#endif

#endif /* FONT_VEC_VFONT_H */
