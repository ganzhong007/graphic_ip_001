/* SPDX-License-Identifier: Apache-2.0 */
#include <font_vec_ft_outline.h>

#include <errno.h>
#include <stdlib.h>
#include <string.h>

font_vec_ft_outline_path_t *font_vec_ft_outline_path_create(unsigned cap_hint)
{
	font_vec_ft_outline_path_t *p;

	if (cap_hint < 8u) {
		cap_hint = 8u;
	}
	p = calloc(1, sizeof(*p));
	if (p == NULL) {
		return NULL;
	}
	p->ev = calloc(cap_hint, sizeof(*p->ev));
	if (p->ev == NULL) {
		free(p);
		return NULL;
	}
	p->cap = cap_hint;
	p->n = 0;
	return p;
}

void font_vec_ft_outline_path_destroy(font_vec_ft_outline_path_t *path)
{
	if (path == NULL) {
		return;
	}
	free(path->ev);
	free(path);
}

int font_vec_ft_outline_path_append(font_vec_ft_outline_path_t *path,
				    const font_vec_ft_outline_event_t *ev)
{
	font_vec_ft_outline_event_t *neu;

	if (path == NULL || ev == NULL) {
		return -EINVAL;
	}
	if (path->n >= path->cap) {
		unsigned ncap = path->cap * 2u;

		neu = realloc(path->ev, ncap * sizeof(*path->ev));
		if (neu == NULL) {
			return -ENOMEM;
		}
		path->ev = neu;
		path->cap = ncap;
	}
	path->ev[path->n++] = *ev;
	return 0;
}

struct bbox_f26 {
	int32_t min_x, min_y, max_x, max_y;
	int valid;
};

static void bbox_add(struct bbox_f26 *b, int32_t x, int32_t y)
{
	if (!b->valid) {
		b->min_x = b->max_x = x;
		b->min_y = b->max_y = y;
		b->valid = 1;
		return;
	}
	if (x < b->min_x) {
		b->min_x = x;
	}
	if (x > b->max_x) {
		b->max_x = x;
	}
	if (y < b->min_y) {
		b->min_y = y;
	}
	if (y > b->max_y) {
		b->max_y = y;
	}
}

static void bbox_from_events(const font_vec_ft_outline_event_t *ev,
			     unsigned ev_n, struct bbox_f26 *b)
{
	unsigned i;

	memset(b, 0, sizeof(*b));
	for (i = 0; i < ev_n; i++) {
		switch (ev[i].type) {
		case FONT_VEC_FT_OUTLINE_MOVE_TO:
		case FONT_VEC_FT_OUTLINE_LINE_TO:
			bbox_add(b, ev[i].to.x, ev[i].to.y);
			break;
		case FONT_VEC_FT_OUTLINE_CONIC_TO:
			bbox_add(b, ev[i].control1.x, ev[i].control1.y);
			bbox_add(b, ev[i].to.x, ev[i].to.y);
			break;
		case FONT_VEC_FT_OUTLINE_CUBIC_TO:
			bbox_add(b, ev[i].control1.x, ev[i].control1.y);
			bbox_add(b, ev[i].control2.x, ev[i].control2.y);
			bbox_add(b, ev[i].to.x, ev[i].to.y);
			break;
		default:
			break;
		}
	}
}

/**
 * Map F26.6 → Q8.8 in destination space.
 * scale_q16 = (usable_px << 16) / extent_f26  (extent already in F26.6).
 */
static int16_t map_x(int32_t x_f26, const struct bbox_f26 *b, int32_t scale_q16,
		     uint32_t margin)
{
	int64_t t = ((int64_t)(x_f26 - b->min_x) * scale_q16) >> 16;
	/* F26.6 → pixel: already absorbed because scale uses F26.6 extent vs px */
	t += (int64_t)margin << 8;
	if (t > 32767) {
		t = 32767;
	}
	if (t < -32768) {
		t = -32768;
	}
	return (int16_t)t;
}

static int16_t map_y(int32_t y_f26, const struct bbox_f26 *b, int32_t scale_q16,
		     uint32_t margin, int flip_y, uint32_t dst_h)
{
	int64_t t;

	if (flip_y) {
		t = ((int64_t)(b->max_y - y_f26) * scale_q16) >> 16;
	} else {
		t = ((int64_t)(y_f26 - b->min_y) * scale_q16) >> 16;
	}
	t += (int64_t)margin << 8;
	(void)dst_h;
	if (t > 32767) {
		t = 32767;
	}
	if (t < -32768) {
		t = -32768;
	}
	return (int16_t)t;
}

static int push_seg(font_vec_seg_t *segs, unsigned max_segs, unsigned *n,
		    uint8_t op, int16_t x0, int16_t y0, int16_t x1, int16_t y1,
		    int16_t x2, int16_t y2)
{
	font_vec_seg_t *s;

	if (*n >= max_segs) {
		return -ENOMEM;
	}
	s = &segs[*n];
	memset(s, 0, sizeof(*s));
	s->op = op;
	s->flags = FONT_VEC_SEG_FLAG_ABS;
	s->x0 = x0;
	s->y0 = y0;
	s->x1 = x1;
	s->y1 = y1;
	s->x2 = x2;
	s->y2 = y2;
	(*n)++;
	return 0;
}

int font_vec_ft_outline_to_segs(const font_vec_ft_outline_event_t *ev,
				unsigned ev_n, font_vec_seg_t *segs,
				unsigned max_segs,
				const font_vec_ft_outline_xform_t *xf,
				unsigned *out_seg_n)
{
	struct bbox_f26 bbox;
	unsigned i, n = 0;
	int in_contour = 0;
	uint32_t usable_w, usable_h;
	int32_t ext_x, ext_y;
	int32_t scale_q16;
	int32_t sx, sy;
	int ret;

	if (ev == NULL || segs == NULL || xf == NULL || out_seg_n == NULL ||
	    xf->dst_w == 0u || xf->dst_h == 0u) {
		return -EINVAL;
	}
	if (xf->margin * 2u >= xf->dst_w || xf->margin * 2u >= xf->dst_h) {
		return -EINVAL;
	}

	bbox_from_events(ev, ev_n, &bbox);
	if (!bbox.valid) {
		return -EINVAL;
	}

	usable_w = xf->dst_w - 2u * xf->margin;
	usable_h = xf->dst_h - 2u * xf->margin;
	ext_x = bbox.max_x - bbox.min_x;
	ext_y = bbox.max_y - bbox.min_y;
	if (ext_x <= 0) {
		ext_x = 1;
	}
	if (ext_y <= 0) {
		ext_y = 1;
	}

	/*
	 * Scale so F26.6 extent maps into usable_* pixels as Q8.8:
	 * q88 = ((coord - origin) * (usable<<8)) / extent_f26
	 * scale_q16 = (usable<<8 << 16) / extent = (usable << 24) / extent
	 * Then (delta * scale_q16) >> 16 yields Q8.8.
	 */
	sx = (int32_t)(((int64_t)usable_w << 24) / ext_x);
	sy = (int32_t)(((int64_t)usable_h << 24) / ext_y);
	scale_q16 = (sx < sy) ? sx : sy;

	for (i = 0; i < ev_n; i++) {
		const font_vec_ft_outline_event_t *e = &ev[i];
		int16_t x0, y0, x1, y1, x2, y2;

		switch (e->type) {
		case FONT_VEC_FT_OUTLINE_MOVE_TO:
			if (in_contour) {
				ret = push_seg(segs, max_segs, &n,
					       FONT_VEC_OP_CLOSE, 0, 0, 0, 0, 0,
					       0);
				if (ret != 0) {
					return ret;
				}
			}
			x0 = map_x(e->to.x, &bbox, scale_q16, xf->margin);
			y0 = map_y(e->to.y, &bbox, scale_q16, xf->margin,
				   xf->flip_y, xf->dst_h);
			ret = push_seg(segs, max_segs, &n, FONT_VEC_OP_MOVE, x0,
				       y0, 0, 0, 0, 0);
			if (ret != 0) {
				return ret;
			}
			in_contour = 1;
			break;

		case FONT_VEC_FT_OUTLINE_LINE_TO:
			x0 = map_x(e->to.x, &bbox, scale_q16, xf->margin);
			y0 = map_y(e->to.y, &bbox, scale_q16, xf->margin,
				   xf->flip_y, xf->dst_h);
			ret = push_seg(segs, max_segs, &n, FONT_VEC_OP_LINE, x0,
				       y0, 0, 0, 0, 0);
			if (ret != 0) {
				return ret;
			}
			in_contour = 1;
			break;

		case FONT_VEC_FT_OUTLINE_CONIC_TO:
			/* QUAD: x1,y1=control, x0,y0=to */
			x1 = map_x(e->control1.x, &bbox, scale_q16, xf->margin);
			y1 = map_y(e->control1.y, &bbox, scale_q16, xf->margin,
				   xf->flip_y, xf->dst_h);
			x0 = map_x(e->to.x, &bbox, scale_q16, xf->margin);
			y0 = map_y(e->to.y, &bbox, scale_q16, xf->margin,
				   xf->flip_y, xf->dst_h);
			ret = push_seg(segs, max_segs, &n, FONT_VEC_OP_QUAD, x0,
				       y0, x1, y1, 0, 0);
			if (ret != 0) {
				return ret;
			}
			in_contour = 1;
			break;

		case FONT_VEC_FT_OUTLINE_CUBIC_TO:
			/* CUBIC: x1,y1=c1, x2,y2=c2, x0,y0=to */
			x1 = map_x(e->control1.x, &bbox, scale_q16, xf->margin);
			y1 = map_y(e->control1.y, &bbox, scale_q16, xf->margin,
				   xf->flip_y, xf->dst_h);
			x2 = map_x(e->control2.x, &bbox, scale_q16, xf->margin);
			y2 = map_y(e->control2.y, &bbox, scale_q16, xf->margin,
				   xf->flip_y, xf->dst_h);
			x0 = map_x(e->to.x, &bbox, scale_q16, xf->margin);
			y0 = map_y(e->to.y, &bbox, scale_q16, xf->margin,
				   xf->flip_y, xf->dst_h);
			ret = push_seg(segs, max_segs, &n, FONT_VEC_OP_CUBIC, x0,
				       y0, x1, y1, x2, y2);
			if (ret != 0) {
				return ret;
			}
			in_contour = 1;
			break;

		case FONT_VEC_FT_OUTLINE_END:
			if (in_contour) {
				ret = push_seg(segs, max_segs, &n,
					       FONT_VEC_OP_CLOSE, 0, 0, 0, 0, 0,
					       0);
				if (ret != 0) {
					return ret;
				}
				in_contour = 0;
			}
			ret = push_seg(segs, max_segs, &n, FONT_VEC_OP_END, 0, 0,
				       0, 0, 0, 0);
			if (ret != 0) {
				return ret;
			}
			*out_seg_n = n;
			return 0;

		default:
			return -EINVAL;
		}
	}

	if (in_contour) {
		ret = push_seg(segs, max_segs, &n, FONT_VEC_OP_CLOSE, 0, 0, 0, 0,
			       0, 0);
		if (ret != 0) {
			return ret;
		}
	}
	ret = push_seg(segs, max_segs, &n, FONT_VEC_OP_END, 0, 0, 0, 0, 0, 0);
	if (ret != 0) {
		return ret;
	}
	*out_seg_n = n;
	return 0;
}

static int16_t clamp_i16(int64_t t)
{
	if (t > 32767) {
		t = 32767;
	}
	if (t < -32768) {
		t = -32768;
	}
	return (int16_t)t;
}

/* pixel_q88 = x_f26 * scale_f26 / 16; mask = pixel - ofs (VG-Lite aligned). */
static int16_t map_metric_x(int32_t x_f26, uint32_t scale_f26, int32_t ofs_x)
{
	int64_t q88 = ((int64_t)x_f26 * (int64_t)scale_f26) / 16;

	q88 -= (int64_t)ofs_x << 8;
	return clamp_i16(q88);
}

static int16_t map_metric_y(int32_t y_f26, uint32_t scale_f26, int32_t box_h,
			    int32_t ofs_y)
{
	int64_t py = ((int64_t)y_f26 * (int64_t)scale_f26) / 16;
	int64_t q88 = ((int64_t)(box_h + ofs_y) << 8) - py;

	return clamp_i16(q88);
}

int font_vec_ft_outline_to_segs_metrics(const font_vec_ft_outline_event_t *ev,
					unsigned ev_n, font_vec_seg_t *segs,
					unsigned max_segs,
					const font_vec_ft_outline_metrics_t *m,
					unsigned *out_seg_n)
{
	unsigned i, n = 0;
	int in_contour = 0;
	int ret;

	if (ev == NULL || segs == NULL || m == NULL || out_seg_n == NULL ||
	    m->box_w == 0u || m->box_h == 0u || m->scale_f26 == 0u) {
		return -EINVAL;
	}

	for (i = 0; i < ev_n; i++) {
		const font_vec_ft_outline_event_t *e = &ev[i];
		int16_t x0, y0, x1, y1, x2, y2;

		switch (e->type) {
		case FONT_VEC_FT_OUTLINE_MOVE_TO:
			if (in_contour) {
				ret = push_seg(segs, max_segs, &n,
					       FONT_VEC_OP_CLOSE, 0, 0, 0, 0, 0,
					       0);
				if (ret != 0) {
					return ret;
				}
			}
			x0 = map_metric_x(e->to.x, m->scale_f26, m->ofs_x);
			y0 = map_metric_y(e->to.y, m->scale_f26, (int32_t)m->box_h,
					  m->ofs_y);
			ret = push_seg(segs, max_segs, &n, FONT_VEC_OP_MOVE, x0,
				       y0, 0, 0, 0, 0);
			if (ret != 0) {
				return ret;
			}
			in_contour = 1;
			break;
		case FONT_VEC_FT_OUTLINE_LINE_TO:
			x0 = map_metric_x(e->to.x, m->scale_f26, m->ofs_x);
			y0 = map_metric_y(e->to.y, m->scale_f26, (int32_t)m->box_h,
					  m->ofs_y);
			ret = push_seg(segs, max_segs, &n, FONT_VEC_OP_LINE, x0,
				       y0, 0, 0, 0, 0);
			if (ret != 0) {
				return ret;
			}
			in_contour = 1;
			break;
		case FONT_VEC_FT_OUTLINE_CONIC_TO:
			x1 = map_metric_x(e->control1.x, m->scale_f26, m->ofs_x);
			y1 = map_metric_y(e->control1.y, m->scale_f26,
					  (int32_t)m->box_h, m->ofs_y);
			x0 = map_metric_x(e->to.x, m->scale_f26, m->ofs_x);
			y0 = map_metric_y(e->to.y, m->scale_f26, (int32_t)m->box_h,
					  m->ofs_y);
			ret = push_seg(segs, max_segs, &n, FONT_VEC_OP_QUAD, x0,
				       y0, x1, y1, 0, 0);
			if (ret != 0) {
				return ret;
			}
			in_contour = 1;
			break;
		case FONT_VEC_FT_OUTLINE_CUBIC_TO:
			x1 = map_metric_x(e->control1.x, m->scale_f26, m->ofs_x);
			y1 = map_metric_y(e->control1.y, m->scale_f26,
					  (int32_t)m->box_h, m->ofs_y);
			x2 = map_metric_x(e->control2.x, m->scale_f26, m->ofs_x);
			y2 = map_metric_y(e->control2.y, m->scale_f26,
					  (int32_t)m->box_h, m->ofs_y);
			x0 = map_metric_x(e->to.x, m->scale_f26, m->ofs_x);
			y0 = map_metric_y(e->to.y, m->scale_f26, (int32_t)m->box_h,
					  m->ofs_y);
			ret = push_seg(segs, max_segs, &n, FONT_VEC_OP_CUBIC, x0,
				       y0, x1, y1, x2, y2);
			if (ret != 0) {
				return ret;
			}
			in_contour = 1;
			break;
		case FONT_VEC_FT_OUTLINE_END:
			if (in_contour) {
				ret = push_seg(segs, max_segs, &n,
					       FONT_VEC_OP_CLOSE, 0, 0, 0, 0, 0,
					       0);
				if (ret != 0) {
					return ret;
				}
				in_contour = 0;
			}
			ret = push_seg(segs, max_segs, &n, FONT_VEC_OP_END, 0, 0,
				       0, 0, 0, 0);
			if (ret != 0) {
				return ret;
			}
			*out_seg_n = n;
			return 0;
		default:
			return -EINVAL;
		}
	}

	if (in_contour) {
		ret = push_seg(segs, max_segs, &n, FONT_VEC_OP_CLOSE, 0, 0, 0, 0,
			       0, 0);
		if (ret != 0) {
			return ret;
		}
	}
	ret = push_seg(segs, max_segs, &n, FONT_VEC_OP_END, 0, 0, 0, 0, 0, 0);
	if (ret != 0) {
		return ret;
	}
	*out_seg_n = n;
	return 0;
}
