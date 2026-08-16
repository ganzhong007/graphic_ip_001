/* SPDX-License-Identifier: Apache-2.0 */
#include <errno.h>
#include <string.h>

#include <zephyr/sys/util.h>

#include <font_vec_draw.h>
#include <font_vec_regs.h>
#include <font_vec_vfont.h>

#define VFONT_UNIT_ID 0x56 /* 'V' */

static int vfont_evaluate(struct font_vec_vfont_unit *unit,
			  const struct font_vec_vfont_task *task)
{
	ARG_UNUSED(unit);

	if (task == NULL || task->type != FONT_VEC_VFONT_TASK_LETTER) {
		return 0;
	}
	if (task->segs == NULL || task->seg_count == 0 || task->mask_a8 == NULL ||
	    task->glyph_w == 0 || task->glyph_h == 0) {
		return 0;
	}
	/* Prefer this unit (LVGL: lower score wins; we use 1 = best here). */
	return 1;
}

static int vfont_dispatch(struct font_vec_vfont_unit *unit,
			  struct font_vec_vfont_task *task)
{
	int ret;
	size_t mask_bytes;

	if (unit == NULL || unit->dev == NULL || unit->fb_rgb565 == NULL ||
	    task == NULL) {
		return -EINVAL;
	}

	mask_bytes = (size_t)task->glyph_w * task->glyph_h;
	memset(task->mask_a8, FONT_VEC_A8_UNINIT, mask_bytes);

	ret = font_vec_draw_a8(unit->dev, task->segs, task->seg_count,
			       task->mask_a8, task->glyph_w, task->glyph_h,
			       task->glyph_w, task->aa_mode, task->opa,
			       task->flat_tol, K_MSEC(8000));
	if (ret != 0) {
		return ret;
	}

	font_vec_blend_a8_rgb565(unit->fb_rgb565, unit->fb_stride_px, unit->fb_w,
				 unit->fb_h, task->mask_a8, task->glyph_w,
				 task->glyph_w, task->glyph_h, task->x, task->y,
				 task->color_rgb565);
	return 0;
}

int font_vec_vfont_unit_init(struct font_vec_vfont_unit *unit,
			     const struct device *dev, uint16_t *fb_rgb565,
			     uint32_t fb_w, uint32_t fb_h, uint32_t fb_stride_px)
{
	if (unit == NULL || dev == NULL || fb_rgb565 == NULL || fb_w == 0 ||
	    fb_h == 0 || fb_stride_px < fb_w) {
		return -EINVAL;
	}

	memset(unit, 0, sizeof(*unit));
	unit->name = "vfont_hw";
	unit->idx = VFONT_UNIT_ID;
	unit->evaluate_cb = vfont_evaluate;
	unit->dispatch_cb = vfont_dispatch;
	unit->dev = dev;
	unit->fb_rgb565 = fb_rgb565;
	unit->fb_w = fb_w;
	unit->fb_h = fb_h;
	unit->fb_stride_px = fb_stride_px;
	return 0;
}

int font_vec_vfont_run_task(struct font_vec_vfont_unit *unit,
			    struct font_vec_vfont_task *task)
{
	int pref;

	if (unit == NULL || unit->evaluate_cb == NULL ||
	    unit->dispatch_cb == NULL || task == NULL) {
		return -EINVAL;
	}

	pref = unit->evaluate_cb(unit, task);
	unit->last_pref = pref;
	if (pref <= 0) {
		return -ENOTSUP;
	}
	return unit->dispatch_cb(unit, task);
}
