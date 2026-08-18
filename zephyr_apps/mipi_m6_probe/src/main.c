#include <zephyr/kernel.h>
#include <zephyr/device.h>
#include <zephyr/devicetree.h>
#include <zephyr/drivers/display.h>
#include <zephyr/sys/printk.h>
#include <zephyr/sys/sys_io.h>
#include <zephyr/sys/device_mmio.h>
#include <zephyr/cache.h>
#include <string.h>

#include <lvgl.h>
#include <libs/freetype/lv_freetype.h>

#include <font_vec_ip.h>
#include <font_vec_lv_draw.h>
#include <font_vec_regs.h>

#include "roboto_regular_ttf.h"

/*
 * M6: LVGL + font_vec LETTER on vg,ram-fb → stretch RGB888 → MIPI VDMA.
 */

#define FONT_VEC_NODE DT_NODELABEL(font_vec)
#define FB_NODE       DT_CHOSEN(zephyr_display)
#define VDMA_PHYS     0x80030000ull
#define VDMA_SIZE     0x10000u

#define PANEL_W       720u
#define PANEL_H       1280u
#define PANEL_BPP     3u
#define PANEL_STRIDE  (PANEL_W * PANEL_BPP)
#define PANEL_BYTES   (PANEL_STRIDE * PANEL_H)

#define LV_W          360u
#define LV_H          640u

#define MM2S_VDMACR           0x00u
#define MM2S_VDMASR           0x04u
#define MM2S_VSIZE            0x50u
#define MM2S_HSIZE            0x54u
#define MM2S_FRMDLY_STRIDE    0x58u
#define MM2S_START_ADDRESS    0x5Cu

static uint8_t s_panel[PANEL_BYTES] __aligned(64);
static mm_reg_t s_vdma;

static void vdma_write(uint32_t off, uint32_t v)
{
	sys_write32(v, s_vdma + off);
}

static uint32_t vdma_read(uint32_t off)
{
	return sys_read32(s_vdma + off);
}

static uint32_t ptr_pa32(void *p)
{
	return (uint32_t)k_mem_phys_addr(p);
}

static void panel_fill(uint8_t r, uint8_t g, uint8_t b)
{
	uint32_t i;

	for (i = 0; i < PANEL_W * PANEL_H; i++) {
		s_panel[i * 3u + 0u] = r;
		s_panel[i * 3u + 1u] = g;
		s_panel[i * 3u + 2u] = b;
	}
}

/* LVGL ARGB8888 LE (B,G,R,A) → panel RGB888, nearest 2× fill */
static void blit_lv_to_panel(const uint8_t *fb)
{
	uint32_t x, y;

	for (y = 0; y < PANEL_H; y++) {
		uint32_t sy = y / 2u;
		const uint8_t *row = &fb[sy * LV_W * 4u];

		for (x = 0; x < PANEL_W; x++) {
			uint32_t sx = x / 2u;
			const uint8_t *p = &row[sx * 4u];
			uint32_t off = y * PANEL_STRIDE + x * 3u;

			s_panel[off + 0u] = p[2]; /* R */
			s_panel[off + 1u] = p[1]; /* G */
			s_panel[off + 2u] = p[0]; /* B */
		}
	}
	sys_cache_data_flush_range(s_panel, sizeof(s_panel));
}

static int vdma_start(void)
{
	uint32_t sr;

	device_map(&s_vdma, (uintptr_t)VDMA_PHYS, VDMA_SIZE, K_MEM_CACHE_NONE);
	k_msleep(300);

	vdma_write(MM2S_VDMACR, 0x4u);
	k_msleep(10);
	vdma_write(MM2S_VDMACR, 0x0u);
	vdma_write(MM2S_START_ADDRESS, ptr_pa32(s_panel));
	vdma_write(MM2S_FRMDLY_STRIDE, PANEL_STRIDE);
	vdma_write(MM2S_HSIZE, PANEL_STRIDE);
	vdma_write(MM2S_VDMACR, 0x3u);
	vdma_write(MM2S_VSIZE, PANEL_H);
	k_msleep(50);
	sr = vdma_read(MM2S_VDMASR);
	printk("mipi M6: VDMASR=%08x\n", sr);
	return (sr & 0x1u) ? -1 : 0;
}

int main(void)
{
	const struct device *ip = DEVICE_DT_GET(FONT_VEC_NODE);
	const struct device *disp = DEVICE_DT_GET(FB_NODE);
	lv_fs_path_ex_t mempath;
	lv_font_t *ft_font;
	lv_obj_t *label;
	lv_style_t style;
	struct display_capabilities caps;
	const uint8_t *fb;
	uint32_t id, ver, i, fb_px, redish = 0, nonzero = 0;
	int ret;

	printk("*** mipi M6: LVGL + font_vec on panel ***\n");

	if (!device_is_ready(ip) || !device_is_ready(disp)) {
		printk("FAIL: device not ready ip=%d disp=%d\n",
		       device_is_ready(ip), device_is_ready(disp));
		return 1;
	}

	id = font_vec_ip_read_id(ip);
	ver = font_vec_ip_read_ver(ip);
	printk("FVEC ID=%08x VER=%08x\n", id, ver);
	if (id != FONT_VEC_ID_VALUE || ver != FONT_VEC_VER_P1E) {
		printk("FAIL: bad ID/VER\n");
		return 1;
	}

	/* Slate blue — brighter than near-black navy so panel isn't "looks black" */
	panel_fill(0x2a, 0x4a, 0x6e);
	sys_cache_data_flush_range(s_panel, sizeof(s_panel));
	if (vdma_start() != 0) {
		printk("FAIL: mipi M6 VDMA halted\n");
		return 1;
	}

	display_get_capabilities(disp, &caps);
	fb = display_get_framebuffer(disp);
	printk("display %ux%u pf=%u fb=%p\n", caps.x_resolution,
	       caps.y_resolution, (unsigned)caps.current_pixel_format, fb);
	if (fb == NULL || caps.x_resolution != LV_W ||
	    caps.y_resolution != LV_H) {
		printk("FAIL: unexpected ram-fb size\n");
		return 1;
	}

	if (!lv_is_initialized() || lv_display_get_default() == NULL) {
		printk("FAIL: LVGL/display\n");
		return 1;
	}

	(void)lv_freetype_init(8);
	ret = font_vec_lv_draw_unit_init();
	printk("lv_draw_unit init ret=%d\n", ret);
	if (ret != 0) {
		printk("FAIL: lv draw unit\n");
		return 1;
	}

	lv_fs_make_path_from_buffer(&mempath, LV_FS_MEMFS_LETTER,
				    roboto_regular_ttf,
				    (uint32_t)roboto_regular_ttf_size, "ttf");
	ft_font = lv_freetype_font_create((const char *)&mempath,
					  LV_FREETYPE_FONT_RENDER_MODE_OUTLINE,
					  72, LV_FREETYPE_FONT_STYLE_NORMAL);
	printk("ft font=%p\n", ft_font);
	if (ft_font == NULL) {
		printk("FAIL: freetype font create\n");
		return 1;
	}

	lv_obj_clean(lv_screen_active());
	lv_obj_set_style_bg_color(lv_screen_active(), lv_color_hex(0x2A4A6E), 0);
	lv_obj_set_style_bg_opa(lv_screen_active(), LV_OPA_COVER, 0);

	lv_style_init(&style);
	lv_style_set_text_font(&style, ft_font);
	lv_style_set_text_color(&style, lv_color_hex(0xE8F0FF));

	label = lv_label_create(lv_screen_active());
	lv_obj_add_style(label, &style, 0);
	lv_label_set_text(label, "A");
	lv_obj_center(label);
	lv_obj_invalidate(lv_screen_active());
	lv_refr_now(lv_display_get_default());
	for (i = 0; i < 50u; i++) {
		lv_timer_handler();
		k_msleep(10);
	}

	printk("eval letter=%u any=%u hw=%u blend=%u\n",
	       font_vec_lv_draw_letter_eval_count(),
	       font_vec_lv_draw_any_eval_count(),
	       font_vec_lv_draw_hw_letter_count(),
	       font_vec_lv_draw_layer_blend_count());

	sys_cache_data_invd_range((void *)fb, LV_W * LV_H * 4u);
	fb_px = LV_W * LV_H;
	for (i = 0; i < fb_px; i++) {
		const uint8_t *p = &fb[i * 4u];
		uint8_t b = p[0], g = p[1], r = p[2];

		if (r | g | b) {
			nonzero++;
		}
		if (r > 40u && r >= g && r >= b) {
			redish++;
		}
	}
	printk("lv fb nonzero=%u lit=%u\n", nonzero, redish);

	if (font_vec_lv_draw_hw_letter_count() == 0u ||
	    font_vec_lv_draw_layer_blend_count() == 0u || nonzero < 50u) {
		printk("FAIL: hw=%u blend=%u nz=%u\n",
		       font_vec_lv_draw_hw_letter_count(),
		       font_vec_lv_draw_layer_blend_count(), nonzero);
		return 1;
	}

	blit_lv_to_panel(fb);
	printk("PASS: mipi M6 lvgl on panel\n");

	while (1) {
		lv_timer_handler();
		blit_lv_to_panel(fb);
		k_msleep(33);
	}
	return 0;
}
