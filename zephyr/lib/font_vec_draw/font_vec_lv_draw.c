/* SPDX-License-Identifier: Apache-2.0 */
#include <errno.h>
#include <string.h>

#include <zephyr/device.h>
#include <zephyr/devicetree.h>
#include <zephyr/kernel.h>
#include <zephyr/sys/util.h>

#include <lvgl.h>
#include <draw/lv_draw_private.h>
#include <draw/lv_draw_label_private.h>
#include <draw/sw/blend/lv_draw_sw_blend.h>
#include <draw/sw/blend/lv_draw_sw_blend_private.h>
#include <libs/freetype/lv_freetype.h>
#include <libs/freetype/lv_freetype_private.h>

#include <font_vec_draw.h>
#include <font_vec_ft_outline.h>
#include <font_vec_ip.h>
#include <font_vec_lv_draw.h>
#include <font_vec_regs.h>

#define DRAW_UNIT_ID_VFONT 0x56
#define FONT_VEC_NODE DT_NODELABEL(font_vec)
#define MASK_MAX 64u
#define FLAT_TOL 0x40u
#define SEG_MAX 64u

typedef struct {
	lv_draw_unit_t base;
} font_vec_lv_unit_t;

static uint32_t letter_eval_cnt;
static uint32_t any_eval_cnt;
static uint32_t hw_letter_cnt;
static uint32_t layer_blend_cnt;
static font_vec_lv_unit_t *s_unit;
static uint8_t s_mask[MASK_MAX * MASK_MAX] __aligned(64);
static font_vec_seg_t s_segs[SEG_MAX] __aligned(64);

static void freetype_outline_event_cb(lv_event_t *e)
{
	lv_freetype_outline_event_param_t *param = lv_event_get_param(e);
	font_vec_ft_outline_path_t *path;
	font_vec_ft_outline_event_t ev;
	unsigned cap;

	if (param == NULL) {
		return;
	}

	switch (lv_event_get_code(e)) {
	case LV_EVENT_CREATE:
		cap = (unsigned)param->sizes.segments_size + 4u;
		path = font_vec_ft_outline_path_create(cap);
		param->outline = path;
		break;
	case LV_EVENT_DELETE:
		font_vec_ft_outline_path_destroy(param->outline);
		param->outline = NULL;
		break;
	case LV_EVENT_INSERT:
		path = param->outline;
		if (path == NULL) {
			break;
		}
		memset(&ev, 0, sizeof(ev));
		ev.type = (font_vec_ft_outline_type_t)param->type;
		ev.to.x = param->to.x;
		ev.to.y = param->to.y;
		ev.control1.x = param->control1.x;
		ev.control1.y = param->control1.y;
		ev.control2.x = param->control2.x;
		ev.control2.y = param->control2.y;
		(void)font_vec_ft_outline_path_append(path, &ev);
		break;
	default:
		break;
	}
}

static void mask_sanitize(uint8_t *mask, uint32_t n)
{
	uint32_t i;

	for (i = 0; i < n; i++) {
		if (mask[i] == FONT_VEC_A8_UNINIT) {
			mask[i] = 0;
		}
	}
}

static int path_to_mask_metrics(const font_vec_ft_outline_path_t *path,
				const lv_font_t *font,
				const lv_font_glyph_dsc_t *g, uint8_t *mask,
				uint32_t w, uint32_t h)
{
	const struct device *dev = DEVICE_DT_GET(FONT_VEC_NODE);
	font_vec_ft_outline_metrics_t m;
	unsigned seg_n = 0;
	int ret;

	if (path == NULL || path->ev == NULL || path->n == 0u || mask == NULL ||
	    font == NULL || g == NULL) {
		return -EINVAL;
	}
	if (!device_is_ready(dev)) {
		return -ENODEV;
	}
	if (w == 0u || h == 0u || w > MASK_MAX || h > MASK_MAX) {
		return -EINVAL;
	}

	m.box_w = w;
	m.box_h = h;
	m.scale_f26 = lv_freetype_outline_get_scale(font);
	m.ofs_x = g->ofs_x;
	m.ofs_y = g->ofs_y;

	ret = font_vec_ft_outline_to_segs_metrics(path->ev, path->n, s_segs,
						  SEG_MAX, &m, &seg_n);
	if (ret != 0 || seg_n == 0u) {
		return (ret != 0) ? ret : -EINVAL;
	}

	memset(mask, FONT_VEC_A8_UNINIT, (size_t)w * h);
	ret = font_vec_draw_a8(dev, s_segs, seg_n, mask, w, h, w, FONT_VEC_AA_4X,
			       0xff, FLAT_TOL, K_MSEC(8000));
	if (ret == 0) {
		hw_letter_cnt++;
		mask_sanitize(mask, w * h);
	}
	return ret;
}

static void draw_letter_cb(lv_draw_task_t *t, lv_draw_glyph_dsc_t *glyph_dsc,
			   lv_draw_fill_dsc_t *fill_dsc, const lv_area_t *fill_area)
{
	const font_vec_ft_outline_path_t *path;
	const lv_font_t *font;
	lv_draw_sw_blend_dsc_t blend;
	lv_area_t mask_area;
	uint32_t w, h;
	int ret;

	ARG_UNUSED(fill_dsc);
	ARG_UNUSED(fill_area);

	if (glyph_dsc == NULL || glyph_dsc->g == NULL ||
	    glyph_dsc->letter_coords == NULL) {
		return;
	}
	if (glyph_dsc->format != LV_FONT_GLYPH_FORMAT_VECTOR) {
		return;
	}
	path = glyph_dsc->glyph_data;
	if (path == NULL) {
		return;
	}

	font = glyph_dsc->g->resolved_font;
	if (font == NULL || !lv_freetype_is_outline_font(font)) {
		return;
	}

	w = (uint32_t)glyph_dsc->g->box_w;
	h = (uint32_t)glyph_dsc->g->box_h;
	if (w == 0u || h == 0u || w > MASK_MAX || h > MASK_MAX) {
		return;
	}

	ret = path_to_mask_metrics(path, font, glyph_dsc->g, s_mask, w, h);
	if (ret != 0) {
		return;
	}

	mask_area = *glyph_dsc->letter_coords;
	memset(&blend, 0, sizeof(blend));
	blend.color = glyph_dsc->color;
	blend.opa = glyph_dsc->opa;
	blend.mask_buf = s_mask;
	blend.mask_area = &mask_area;
	blend.mask_stride = w;
	blend.blend_area = glyph_dsc->letter_coords;
	blend.mask_res = LV_DRAW_SW_MASK_RES_CHANGED;
	lv_draw_sw_blend(t, &blend);
	layer_blend_cnt++;
}

static bool task_is_outline_text(lv_draw_task_t *task)
{
	if (task->type == LV_DRAW_TASK_TYPE_LABEL) {
		const lv_draw_label_dsc_t *dsc = task->draw_dsc;

		return dsc != NULL && dsc->font != NULL &&
		       lv_freetype_is_outline_font(dsc->font);
	}
	if (task->type == LV_DRAW_TASK_TYPE_LETTER) {
		const lv_draw_letter_dsc_t *dsc = task->draw_dsc;

		return dsc != NULL && dsc->font != NULL &&
		       lv_freetype_is_outline_font(dsc->font);
	}
	return false;
}

static int32_t vfont_evaluate(lv_draw_unit_t *draw_unit, lv_draw_task_t *task)
{
	ARG_UNUSED(draw_unit);

	any_eval_cnt++;
	if (task->type == LV_DRAW_TASK_TYPE_LETTER ||
	    task->type == LV_DRAW_TASK_TYPE_LABEL) {
		letter_eval_cnt++;
		if (task_is_outline_text(task) && task->preference_score > 70) {
			task->preference_score = 70;
			task->preferred_draw_unit_id = DRAW_UNIT_ID_VFONT;
		}
	}
	return 0;
}

static void execute_task(lv_draw_task_t *t)
{
	if (t->type == LV_DRAW_TASK_TYPE_LABEL) {
		const lv_draw_label_dsc_t *dsc = t->draw_dsc;

		if (dsc != NULL) {
			lv_draw_label_iterate_characters(t, dsc, &t->area,
							 draw_letter_cb);
		}
	} else if (t->type == LV_DRAW_TASK_TYPE_LETTER) {
		const lv_draw_letter_dsc_t *dsc = t->draw_dsc;
		lv_draw_glyph_dsc_t glyph_dsc;
		lv_point_t pos;

		if (dsc == NULL) {
			return;
		}
		lv_draw_glyph_dsc_init(&glyph_dsc);
		glyph_dsc.opa = dsc->opa;
		glyph_dsc.color = dsc->color;
		glyph_dsc.rotation = dsc->rotation;
		glyph_dsc.pivot = dsc->pivot;
		pos.x = t->area.x1;
		pos.y = t->area.y1;
		lv_draw_unit_draw_letter(t, &glyph_dsc, &pos, dsc->font, dsc->unicode,
					 draw_letter_cb);
	}
}

static int32_t vfont_dispatch(lv_draw_unit_t *draw_unit, lv_layer_t *layer)
{
	lv_draw_task_t *t;

	ARG_UNUSED(draw_unit);

	t = lv_draw_get_available_task(layer, NULL, DRAW_UNIT_ID_VFONT);
	if (t == NULL || t->preferred_draw_unit_id != DRAW_UNIT_ID_VFONT) {
		return LV_DRAW_UNIT_IDLE;
	}

	if (lv_draw_layer_alloc_buf(layer) == NULL) {
		return LV_DRAW_UNIT_IDLE;
	}

	t->state = LV_DRAW_TASK_STATE_IN_PROGRESS;
	execute_task(t);
	t->state = LV_DRAW_TASK_STATE_FINISHED;
	lv_draw_dispatch_request();
	return 1;
}

int font_vec_lv_draw_unit_init(void)
{
	if (s_unit != NULL) {
		return 0;
	}
	if (!lv_is_initialized()) {
		return -EAGAIN;
	}

	lv_freetype_outline_add_event(freetype_outline_event_cb, LV_EVENT_ALL,
				      NULL);

	s_unit = (font_vec_lv_unit_t *)lv_draw_create_unit(
		sizeof(font_vec_lv_unit_t));
	if (s_unit == NULL) {
		return -ENOMEM;
	}
	s_unit->base.name = "vfont_hw";
	s_unit->base.dispatch_cb = vfont_dispatch;
	s_unit->base.evaluate_cb = vfont_evaluate;
	letter_eval_cnt = 0;
	any_eval_cnt = 0;
	hw_letter_cnt = 0;
	layer_blend_cnt = 0;
	return 0;
}

uint32_t font_vec_lv_draw_letter_eval_count(void)
{
	return letter_eval_cnt;
}

uint32_t font_vec_lv_draw_any_eval_count(void)
{
	return any_eval_cnt;
}

uint32_t font_vec_lv_draw_hw_letter_count(void)
{
	return hw_letter_cnt;
}

uint32_t font_vec_lv_draw_layer_blend_count(void)
{
	return layer_blend_cnt;
}
