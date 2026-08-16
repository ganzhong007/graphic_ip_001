/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Baked FreeType outline for NotoSansSC-Regular 'A' @ ref_size=128
 * (LV_FREETYPE_OUTLINE_REF_SIZE_DEF). Source:
 * lvgl/tests/.../test_freetype_outline.c expected_outline_points[].
 * Coordinates are raw F26.6 from FT_Outline_Decompose.
 */
#include <font_vec_ft_outline.h>

static const font_vec_ft_outline_event_t glyph_A_events[] = {
	{FONT_VEC_FT_OUTLINE_MOVE_TO, {33, 0}, {0, 0}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_LINE_TO, {2064, 6005}, {0, 0}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_LINE_TO, {2908, 6005}, {0, 0}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_LINE_TO, {4948, 0}, {0, 0}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_LINE_TO, {4145, 0}, {0, 0}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_LINE_TO, {3097, 3359}, {0, 0}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_CONIC_TO, {2785, 4370}, {2933, 3875}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_CONIC_TO, {2490, 5390}, {2638, 4866}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_LINE_TO, {2458, 5390}, {0, 0}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_CONIC_TO, {2166, 4370}, {2318, 4866}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_CONIC_TO, {1860, 3359}, {2015, 3875}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_LINE_TO, {795, 0}, {0, 0}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_LINE_TO, {33, 0}, {0, 0}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_MOVE_TO, {1090, 1835}, {0, 0}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_LINE_TO, {1090, 2433}, {0, 0}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_LINE_TO, {3858, 2433}, {0, 0}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_LINE_TO, {3858, 1835}, {0, 0}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_LINE_TO, {1090, 1835}, {0, 0}, {0, 0}},
	{FONT_VEC_FT_OUTLINE_END, {0, 0}, {0, 0}, {0, 0}},
};

unsigned font_vec_glyph_A_build_segs(font_vec_seg_t *segs, unsigned max_segs,
				     uint32_t w, uint32_t h)
{
	font_vec_ft_outline_xform_t xf = {
		.dst_w = w,
		.dst_h = h,
		.margin = 2u,
		.flip_y = 1,
	};
	unsigned n = 0;
	int ret;

	if (segs == NULL || max_segs == 0u || w == 0u || h == 0u) {
		return 0;
	}

	ret = font_vec_ft_outline_to_segs(
		glyph_A_events,
		(unsigned)(sizeof(glyph_A_events) / sizeof(glyph_A_events[0])),
		segs, max_segs, &xf, &n);
	if (ret != 0) {
		return 0;
	}
	return n;
}
