#include <zephyr/kernel.h>
#include <zephyr/device.h>
#include <zephyr/devicetree.h>
#include <zephyr/sys/printk.h>
#include <string.h>

#include <lvgl.h>
#include <libs/freetype/lv_freetype.h>

#include <font_vec_ip.h>
#include <font_vec_draw.h>
#include <font_vec_vfont.h>
#include <font_vec_lv_draw.h>
#include <font_vec_ft_outline.h>
#include <font_vec_regs.h>
#include <font_vec_seg.h>

#include "roboto_regular_ttf.h"

#define FONT_VEC_NODE DT_NODELABEL(font_vec)

#define DST_W 32u
#define DST_H 32u
#define DST_INIT FONT_VEC_A8_UNINIT
#define MAX_EDGES 64u
#define MAX_FLAT_DEPTH 5u
#define FLAT_TOL 0x40
#define AA_N 4u
#define FG_RGB565 0xF800u /* red — visible blend on black canvas */

static uint8_t dst_buf[DST_W * DST_H] __aligned(64);
static font_vec_seg_t outline[32] __aligned(64);
static uint8_t golden[DST_W * DST_H];
static uint16_t fb_hw[DST_W * DST_H] __aligned(64);
static uint16_t fb_golden[DST_W * DST_H];

static int16_t iabs16(int16_t v)
{
	return (v < 0) ? (int16_t)(-v) : v;
}

static int flat_quad_ok(int16_t x0, int16_t y0, int16_t x1, int16_t y1,
			int16_t x2, int16_t y2, int16_t tol)
{
	int16_t mx = (int16_t)((x0 + x2) >> 1);
	int16_t my = (int16_t)((y0 + y2) >> 1);

	return (iabs16((int16_t)(x1 - mx)) <= tol) &&
	       (iabs16((int16_t)(y1 - my)) <= tol);
}

static int flat_cubic_ok(int16_t x0, int16_t y0, int16_t x1, int16_t y1,
			 int16_t x2, int16_t y2, int16_t x3, int16_t y3,
			 int16_t tol)
{
	int16_t mx = (int16_t)((x0 + x3) >> 1);
	int16_t my = (int16_t)((y0 + y3) >> 1);

	return (iabs16((int16_t)(x1 - mx)) <= tol) &&
	       (iabs16((int16_t)(y1 - my)) <= tol) &&
	       (iabs16((int16_t)(x2 - mx)) <= tol) &&
	       (iabs16((int16_t)(y2 - my)) <= tol);
}

static void add_edge_q88(int16_t x0, int16_t y0, int16_t x1, int16_t y1,
			 int16_t *ex0, int16_t *ey0, int16_t *ex1, int16_t *ey1,
			 unsigned *n)
{
	int16_t t;

	if (y0 == y1 || *n >= MAX_EDGES) {
		return;
	}
	if (y0 > y1) {
		t = x0; x0 = x1; x1 = t;
		t = y0; y0 = y1; y1 = t;
	}
	ex0[*n] = x0;
	ey0[*n] = y0;
	ex1[*n] = x1;
	ey1[*n] = y1;
	(*n)++;
}

static int16_t q_avg(int16_t a, int16_t b)
{
	return (int16_t)((a + b) >> 1);
}

static void flatten_quad(int16_t x0, int16_t y0, int16_t x1, int16_t y1,
			 int16_t x2, int16_t y2, unsigned depth,
			 int16_t *ex0, int16_t *ey0, int16_t *ex1, int16_t *ey1,
			 unsigned *edge_n)
{
	if (flat_quad_ok(x0, y0, x1, y1, x2, y2, (int16_t)FLAT_TOL) ||
	    depth >= MAX_FLAT_DEPTH) {
		add_edge_q88(x0, y0, x2, y2, ex0, ey0, ex1, ey1, edge_n);
		return;
	}
	{
		int16_t m01x = q_avg(x0, x1), m01y = q_avg(y0, y1);
		int16_t m12x = q_avg(x1, x2), m12y = q_avg(y1, y2);
		int16_t m012x = q_avg(m01x, m12x), m012y = q_avg(m01y, m12y);

		flatten_quad(x0, y0, m01x, m01y, m012x, m012y, depth + 1,
			     ex0, ey0, ex1, ey1, edge_n);
		flatten_quad(m012x, m012y, m12x, m12y, x2, y2, depth + 1,
			     ex0, ey0, ex1, ey1, edge_n);
	}
}

static void flatten_cubic(int16_t x0, int16_t y0, int16_t x1, int16_t y1,
			  int16_t x2, int16_t y2, int16_t x3, int16_t y3,
			  unsigned depth,
			  int16_t *ex0, int16_t *ey0, int16_t *ex1, int16_t *ey1,
			  unsigned *edge_n)
{
	if (flat_cubic_ok(x0, y0, x1, y1, x2, y2, x3, y3, (int16_t)FLAT_TOL) ||
	    depth >= MAX_FLAT_DEPTH) {
		add_edge_q88(x0, y0, x3, y3, ex0, ey0, ex1, ey1, edge_n);
		return;
	}
	{
		int16_t m01x = q_avg(x0, x1), m01y = q_avg(y0, y1);
		int16_t m12x = q_avg(x1, x2), m12y = q_avg(y1, y2);
		int16_t m23x = q_avg(x2, x3), m23y = q_avg(y2, y3);
		int16_t m012x = q_avg(m01x, m12x), m012y = q_avg(m01y, m12y);
		int16_t m123x = q_avg(m12x, m23x), m123y = q_avg(m12y, m23y);
		int16_t m0123x = q_avg(m012x, m123x), m0123y = q_avg(m012y, m123y);

		flatten_cubic(x0, y0, m01x, m01y, m012x, m012y, m0123x, m0123y,
			      depth + 1, ex0, ey0, ex1, ey1, edge_n);
		flatten_cubic(m0123x, m0123y, m123x, m123y, m23x, m23y, x3, y3,
			      depth + 1, ex0, ey0, ex1, ey1, edge_n);
	}
}

/* Mirror RTL sample_y_q88 for aa_n=4. */
static int16_t sample_y_q88(int y, unsigned aa_i, unsigned aa_n)
{
	static const int16_t off4[4] = {0x20, 0x60, 0xA0, 0xE0};

	if (aa_n <= 1u) {
		return (int16_t)((y << 8) + 0x80);
	}
	if (aa_n == 4u) {
		return (int16_t)((y << 8) + off4[aa_i & 3u]);
	}
	/* 8x: 0x10 + aa_i*0x20 */
	return (int16_t)((y << 8) + 0x10 + (int)((aa_i & 7u) << 5));
}

static void soft_raster(const font_vec_seg_t *segs, unsigned seg_n,
			uint8_t *out, uint8_t alpha, unsigned aa_n)
{
	int16_t ex0[MAX_EDGES], ey0[MAX_EDGES], ex1[MAX_EDGES], ey1[MAX_EDGES];
	unsigned edge_n = 0;
	int16_t cur_qx = 0, cur_qy = 0, ps_qx = 0, ps_qy = 0;
	unsigned i;
	int y;

	memset(out, DST_INIT, DST_W * DST_H);

	for (i = 0; i < seg_n; i++) {
		const font_vec_seg_t *s = &segs[i];

		switch (s->op) {
		case FONT_VEC_OP_MOVE:
			cur_qx = s->x0;
			cur_qy = s->y0;
			ps_qx = s->x0;
			ps_qy = s->y0;
			break;
		case FONT_VEC_OP_LINE:
			add_edge_q88(cur_qx, cur_qy, s->x0, s->y0, ex0, ey0, ex1,
				     ey1, &edge_n);
			cur_qx = s->x0;
			cur_qy = s->y0;
			break;
		case FONT_VEC_OP_QUAD:
			flatten_quad(cur_qx, cur_qy, s->x1, s->y1, s->x0, s->y0,
				     0, ex0, ey0, ex1, ey1, &edge_n);
			cur_qx = s->x0;
			cur_qy = s->y0;
			break;
		case FONT_VEC_OP_CUBIC:
			flatten_cubic(cur_qx, cur_qy, s->x1, s->y1, s->x2, s->y2,
				      s->x0, s->y0, 0, ex0, ey0, ex1, ey1,
				      &edge_n);
			cur_qx = s->x0;
			cur_qy = s->y0;
			break;
		case FONT_VEC_OP_CLOSE:
			add_edge_q88(cur_qx, cur_qy, ps_qx, ps_qy, ex0, ey0, ex1,
				     ey1, &edge_n);
			cur_qx = ps_qx;
			cur_qy = ps_qy;
			break;
		case FONT_VEC_OP_END:
			i = seg_n;
			break;
		default:
			break;
		}
	}

	for (y = 0; y < (int)DST_H; y++) {
		uint8_t cover[DST_W];
		unsigned ai;

		memset(cover, 0, sizeof(cover));

		for (ai = 0; ai < aa_n; ai++) {
			int16_t sy = sample_y_q88(y, ai, aa_n);
			int16_t xings[16];
			unsigned xn = 0;
			unsigned e, pass, idx;
			int16_t tmp;

			for (e = 0; e < edge_n; e++) {
				if (sy >= ey0[e] && sy < ey1[e] && xn < 16) {
					int32_t dx = (int32_t)ex1[e] -
						     (int32_t)ex0[e];
					int32_t dy = (int32_t)ey1[e] -
						     (int32_t)ey0[e];
					int32_t dy_scan =
						(int32_t)sy - (int32_t)ey0[e];
					int32_t xhit;

					if (ex0[e] == ex1[e]) {
						xhit = ex0[e];
					} else {
						xhit = (int32_t)ex0[e] +
						       (dx * dy_scan) / dy;
					}
					xings[xn++] = (int16_t)xhit;
				}
			}
			do {
				pass = 0;
				for (idx = 0; idx + 1 < xn; idx++) {
					if (xings[idx] > xings[idx + 1]) {
						tmp = xings[idx];
						xings[idx] = xings[idx + 1];
						xings[idx + 1] = tmp;
						pass = 1;
					}
				}
			} while (pass);

			for (idx = 0; idx + 1 < xn; idx += 2) {
				int x0 = xings[idx] >> 8;
				int x1 = xings[idx + 1] >> 8;
				int x;

				if (x0 < 0) {
					x0 = 0;
				}
				if (x0 > (int)DST_W) {
					x0 = (int)DST_W;
				}
				if (x1 < 0) {
					x1 = 0;
				}
				if (x1 > (int)DST_W) {
					x1 = (int)DST_W;
				}
				for (x = x0; x < x1; x++) {
					if (cover[x] < aa_n) {
						cover[x]++;
					}
				}
			}
		}

		for (i = 0; i < DST_W; i++) {
			if (cover[i] != 0) {
				/* Match RTL: (cov * alpha) >> log2(aa_n) */
				if (aa_n == 4u) {
					out[y * DST_W + i] =
						(uint8_t)((cover[i] * alpha) >> 2);
				} else if (aa_n == 8u) {
					out[y * DST_W + i] =
						(uint8_t)((cover[i] * alpha) >> 3);
				} else {
					out[y * DST_W + i] = alpha;
				}
			}
		}
	}
}

int main(void)
{
	const struct device *dev = DEVICE_DT_GET(FONT_VEC_NODE);
	struct font_vec_vfont_unit unit;
	struct font_vec_vfont_task task;
	font_vec_ft_outline_xform_t xf;
	font_vec_ft_outline_path_t *path;
	lv_fs_path_ex_t mempath;
	lv_font_t *ft_font;
	lv_font_glyph_dsc_t g_dsc;
	lv_obj_t *label;
	lv_style_t style;
	const void *glyph_data;
	uint32_t id, ver, st, perf;
	int ret;
	unsigned i, segs = 0;
	unsigned bad_a8 = 0, bad_rgb = 0;
	unsigned hw_nz = 0, soft_nz = 0;
	uint8_t alpha = (uint8_t)((0xFFu * 0xFFu) >> 8);

	printk("*** font_vec probe (P2e FreeType LETTER + TF-A) ***\n");
	k_msleep(100);
	printk("sleep ok\n");

	if (!device_is_ready(dev)) {
		printk("FAIL: device not ready\n");
		return 0;
	}

	id = font_vec_ip_read_id(dev);
	ver = font_vec_ip_read_ver(dev);
	st = font_vec_ip_read_status(dev);
	printk("ID=%08x VER=%08x STATUS=%08x irqn=%u\n", id, ver, st,
	       DT_IRQN(FONT_VEC_NODE));

	if (id != FONT_VEC_ID_VALUE || ver != FONT_VEC_VER_P1E) {
		printk("FAIL: bad ID/VER\n");
		return 0;
	}

	if (!lv_is_initialized()) {
		printk("FAIL: LVGL not initialized\n");
		return 0;
	}
	if (lv_display_get_default() == NULL) {
		printk("FAIL: no LVGL display\n");
		return 0;
	}

	ret = lv_freetype_init(8);
	printk("freetype init ret=%d (0=already/fail enum, 1=ok)\n", (int)ret);
	/* Zephyr LVGL already calls lv_freetype_init() from lv_init(). */

	ret = font_vec_lv_draw_unit_init();
	printk("lv_draw_unit init ret=%d\n", ret);
	if (ret != 0) {
		printk("FAIL: lv draw unit\n");
		return 0;
	}

	lv_fs_make_path_from_buffer(&mempath, LV_FS_MEMFS_LETTER,
				    roboto_regular_ttf,
				    (uint32_t)roboto_regular_ttf_size, "ttf");
	ft_font = lv_freetype_font_create((const char *)&mempath,
					  LV_FREETYPE_FONT_RENDER_MODE_OUTLINE,
					  28, LV_FREETYPE_FONT_STYLE_NORMAL);
	printk("ft font=%p ttf_size=%u\n", ft_font,
	       (unsigned)roboto_regular_ttf_size);
	if (ft_font == NULL) {
		printk("FAIL: freetype font create\n");
		return 0;
	}

	lv_obj_clean(lv_screen_active());
	lv_style_init(&style);
	lv_style_set_text_font(&style, ft_font);
	lv_style_set_text_color(&style, lv_color_hex(0xFF0000));
	label = lv_label_create(lv_screen_active());
	lv_obj_add_style(label, &style, 0);
	lv_label_set_text(label, "A");
	lv_obj_center(label);
	lv_obj_invalidate(lv_screen_active());
	lv_refr_now(lv_display_get_default());
	for (i = 0; i < 40u; i++) {
		lv_timer_handler();
		k_msleep(10);
	}
	printk("lvgl letter_eval=%u any_eval=%u hw_letter=%u\n",
	       font_vec_lv_draw_letter_eval_count(),
	       font_vec_lv_draw_any_eval_count(),
	       font_vec_lv_draw_hw_letter_count());

	memset(&g_dsc, 0, sizeof(g_dsc));
	if (!lv_font_get_glyph_dsc(ft_font, &g_dsc, (uint32_t)'A', 0)) {
		printk("FAIL: glyph dsc A\n");
		return 0;
	}
	glyph_data = lv_font_get_glyph_bitmap(&g_dsc, NULL);
	path = (font_vec_ft_outline_path_t *)glyph_data;
	printk("glyph A format=%d path=%p ev_n=%u\n", (int)g_dsc.format, path,
	       path ? path->n : 0u);
	if (path == NULL || path->n == 0u) {
		printk("FAIL: outline path empty\n");
		return 0;
	}

	memset(outline, 0, sizeof(outline));
	memset(&xf, 0, sizeof(xf));
	xf.dst_w = DST_W;
	xf.dst_h = DST_H;
	xf.margin = 2u;
	xf.flip_y = 1;
	ret = font_vec_ft_outline_to_segs(path->ev, path->n, outline,
					  (unsigned)(sizeof(outline) /
						     sizeof(outline[0])),
					  &xf, &segs);
	printk("ft live A segs=%u conv_ret=%d\n", segs, ret);
	if (ret != 0 || segs == 0u) {
		printk("FAIL: live outline to segs\n");
		return 0;
	}
	soft_raster(outline, segs, golden, alpha, AA_N);

	memset(fb_hw, 0, sizeof(fb_hw));
	memset(fb_golden, 0, sizeof(fb_golden));
	ret = font_vec_vfont_unit_init(&unit, dev, fb_hw, DST_W, DST_H, DST_W);
	if (ret != 0) {
		printk("FAIL: vfont unit init %d\n", ret);
		return 0;
	}

	memset(&task, 0, sizeof(task));
	task.type = FONT_VEC_VFONT_TASK_LETTER;
	task.x = 0;
	task.y = 0;
	task.color_rgb565 = FG_RGB565;
	task.segs = outline;
	task.seg_count = segs;
	task.glyph_w = DST_W;
	task.glyph_h = DST_H;
	task.aa_mode = FONT_VEC_AA_4X;
	task.opa = 0xff;
	task.flat_tol = FLAT_TOL;
	task.mask_a8 = dst_buf;

	ret = font_vec_vfont_run_task(&unit, &task);
	st = font_vec_ip_read_status(dev);
	perf = font_vec_ip_perf_cycles(dev);
	printk("vfont ret=%d pref=%d STATUS=%08x PERF=%u\n", ret, unit.last_pref,
	       st, perf);

	font_vec_blend_a8_rgb565(fb_golden, DST_W, DST_W, DST_H, golden, DST_W,
				 DST_W, DST_H, 0, 0, FG_RGB565);

	for (i = 0; i < sizeof(dst_buf); i++) {
		if (dst_buf[i] != DST_INIT) {
			hw_nz++;
		}
		if (golden[i] != DST_INIT) {
			soft_nz++;
		}
		if (dst_buf[i] != golden[i]) {
			bad_a8++;
			if (bad_a8 <= 8) {
				printk("a8 mismatch @%u got=%02x exp=%02x\n", i,
				       dst_buf[i], golden[i]);
			}
		}
	}
	printk("a8 nonzero hw=%u golden=%u bad=%u\n", hw_nz, soft_nz, bad_a8);

	printk("BEGIN_A8 %u %u hw\n", DST_W, DST_H);
	for (i = 0; i < sizeof(dst_buf); i++) {
		printk("%02x", dst_buf[i]);
		if ((i & 31u) == 31u) {
			printk("\n");
		}
	}
	printk("END_A8 hw\n");
	printk("BEGIN_A8 %u %u golden\n", DST_W, DST_H);
	for (i = 0; i < sizeof(golden); i++) {
		printk("%02x", golden[i]);
		if ((i & 31u) == 31u) {
			printk("\n");
		}
	}
	printk("END_A8 golden\n");

	for (i = 0; i < DST_W * DST_H; i++) {
		if (fb_hw[i] != fb_golden[i]) {
			bad_rgb++;
			if (bad_rgb <= 8) {
				printk("rgb mismatch @%u got=%04x exp=%04x\n", i,
				       fb_hw[i], fb_golden[i]);
			}
		}
	}
	printk("rgb565 bad=%u unit=%s\n", bad_rgb, unit.name);

	if (ret == 0 && bad_a8 == 0 && bad_rgb == 0 && soft_nz > 0 &&
	    font_vec_lv_draw_letter_eval_count() > 0u &&
	    font_vec_lv_draw_hw_letter_count() > 0u) {
		printk("PASS: font_vec P2e freetype LETTER\n");
	} else {
		printk("FAIL: ret=%d bad_a8=%u bad_rgb=%u soft_nz=%u "
		       "eval=%u/%u hw=%u\n",
		       ret, bad_a8, bad_rgb, soft_nz,
		       font_vec_lv_draw_letter_eval_count(),
		       font_vec_lv_draw_any_eval_count(),
		       font_vec_lv_draw_hw_letter_count());
	}
	return 0;
}
