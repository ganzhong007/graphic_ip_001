#include <zephyr/kernel.h>
#include <zephyr/device.h>
#include <zephyr/devicetree.h>
#include <zephyr/drivers/display.h>
#include <zephyr/sys/printk.h>
#include <string.h>

#include <lvgl.h>
#include <libs/freetype/lv_freetype.h>

#include <font_vec_ip.h>
#include <font_vec_lv_draw.h>
#include <font_vec_regs.h>

#include "roboto_regular_ttf.h"

#define FONT_VEC_NODE DT_NODELABEL(font_vec)
#define FB_NODE DT_CHOSEN(zephyr_display)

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
	uint32_t id, ver;
	uint32_t i, fb_px, redish = 0, nonzero = 0;
	int ret;

	printk("*** font_vec probe (P2f layer blend + RAM FB) ***\n");
	k_msleep(100);
	printk("sleep ok\n");

	if (!device_is_ready(ip) || !device_is_ready(disp)) {
		printk("FAIL: device not ready ip=%d disp=%d\n",
		       device_is_ready(ip), device_is_ready(disp));
		return 0;
	}

	id = font_vec_ip_read_id(ip);
	ver = font_vec_ip_read_ver(ip);
	printk("ID=%08x VER=%08x\n", id, ver);
	if (id != FONT_VEC_ID_VALUE || ver != FONT_VEC_VER_P1E) {
		printk("FAIL: bad ID/VER\n");
		return 0;
	}

	display_get_capabilities(disp, &caps);
	fb = display_get_framebuffer(disp);
	printk("display %ux%u pf=%u fb=%p\n", caps.x_resolution,
	       caps.y_resolution, (unsigned)caps.current_pixel_format, fb);
	if (fb == NULL || caps.x_resolution == 0u || caps.y_resolution == 0u) {
		printk("FAIL: no framebuffer\n");
		return 0;
	}

	if (!lv_is_initialized() || lv_display_get_default() == NULL) {
		printk("FAIL: LVGL/display\n");
		return 0;
	}

	(void)lv_freetype_init(8);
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
					  36, LV_FREETYPE_FONT_STYLE_NORMAL);
	printk("ft font=%p\n", ft_font);
	if (ft_font == NULL) {
		printk("FAIL: freetype font create\n");
		return 0;
	}

	lv_obj_clean(lv_screen_active());
	lv_obj_set_style_bg_color(lv_screen_active(), lv_color_black(), 0);
	lv_obj_set_style_bg_opa(lv_screen_active(), LV_OPA_COVER, 0);

	lv_style_init(&style);
	lv_style_set_text_font(&style, ft_font);
	lv_style_set_text_color(&style, lv_color_hex(0xFF0000));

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

	fb_px = (uint32_t)caps.x_resolution * (uint32_t)caps.y_resolution;
	/* ARGB8888: bytes B,G,R,A (little-endian on A53) or platform order */
	for (i = 0; i < fb_px; i++) {
		const uint8_t *p = &fb[i * 4u];
		uint8_t b = p[0], g = p[1], r = p[2];

		if (r | g | b) {
			nonzero++;
		}
		if (r > 40u && r > g + 10u && r > b + 10u) {
			redish++;
		}
	}
	printk("fb nonzero=%u redish=%u\n", nonzero, redish);

	if (font_vec_lv_draw_hw_letter_count() > 0u &&
	    font_vec_lv_draw_layer_blend_count() > 0u && redish > 10u) {
		printk("PASS: font_vec P2f layer blend FB\n");
	} else {
		printk("FAIL: hw=%u blend=%u redish=%u\n",
		       font_vec_lv_draw_hw_letter_count(),
		       font_vec_lv_draw_layer_blend_count(), redish);
	}
	return 0;
}
