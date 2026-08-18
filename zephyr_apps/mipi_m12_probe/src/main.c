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

#include <wp3d_render_ip.h>
#include <wp3d_regs.h>
#include <wp3d_types.h>

#include "notosans_sc_subset_ttf.h"

/*
 * M12: AuraCore + 矢量 + rotating WP3D → MIPI showcase.
 * BG #2A4A6E (readable slate blue).
 */

#define FONT_VEC_NODE DT_NODELABEL(font_vec)
#define WP3D_NODE     DT_NODELABEL(wp3d)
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

#define WP_W          64u
#define WP_H          64u
#define WP_SCALE      4u
#define WP_BLIT_W     (WP_W * WP_SCALE)
#define WP_BLIT_H     (WP_H * WP_SCALE)
#define WP_X0         ((PANEL_W - WP_BLIT_W) / 2u)
#define WP_Y0         900u

#define BG_R          0x2au
#define BG_G          0x4au
#define BG_B          0x6eu

#define MM2S_VDMACR           0x00u
#define MM2S_VDMASR           0x04u
#define MM2S_VSIZE            0x50u
#define MM2S_HSIZE            0x54u
#define MM2S_FRMDLY_STRIDE    0x58u
#define MM2S_START_ADDRESS    0x5Cu

static uint8_t s_panel[PANEL_BYTES] __aligned(64);
static uint32_t s_wp[WP_W * WP_H] __aligned(64);
static wp3d_vertex_t s_vtx[8] __aligned(64);
static wp3d_edge_t s_edge[8] __aligned(64);
static wp3d_particle_t s_prt[4] __aligned(64);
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

			s_panel[off + 0u] = p[2];
			s_panel[off + 1u] = p[1];
			s_panel[off + 2u] = p[0];
		}
	}
}

static void blit_wp_scaled(void)
{
	uint32_t x, y;

	sys_cache_data_invd_range(s_wp, sizeof(s_wp));
	for (y = 0; y < WP_BLIT_H; y++) {
		uint32_t sy = y / WP_SCALE;
		uint32_t py = WP_Y0 + y;
		uint32_t row = sy * WP_W;

		for (x = 0; x < WP_BLIT_W; x++) {
			uint32_t sx = x / WP_SCALE;
			uint32_t argb = s_wp[row + sx];
			uint32_t px = WP_X0 + x;
			uint32_t off;

			if ((argb & 0x00ffffffu) == 0u) {
				continue;
			}
			off = py * PANEL_STRIDE + px * 3u;
			s_panel[off + 0u] = (uint8_t)((argb >> 16) & 0xffu);
			s_panel[off + 1u] = (uint8_t)((argb >> 8) & 0xffu);
			s_panel[off + 2u] = (uint8_t)(argb & 0xffu);
		}
	}
}

/* Q15 sin for 0..15 * 22.5° (full turn in 16 steps) */
static const int16_t s_sin16[16] = {
	0, 12539, 23170, 30273, 32767, 30273, 23170, 12539,
	0, -12539, -23170, -30273, -32767, -30273, -23170, -12539
};

static void fill_wp_scene(uint32_t step)
{
	const int16_t cx = 32, cy = 32, rad = 22;
	const int16_t ox[4] = { -rad, rad, rad, -rad };
	const int16_t oy[4] = { -rad, -rad, rad, rad };
	uint32_t a = step & 15u;
	int16_t sn = s_sin16[a];
	int16_t cs = s_sin16[(a + 4u) & 15u]; /* cos = sin(a+90°) */
	uint32_t i;

	for (i = 0; i < 4u; i++) {
		int32_t rx = ((int32_t)ox[i] * cs - (int32_t)oy[i] * sn) >> 15;
		int32_t ry = ((int32_t)ox[i] * sn + (int32_t)oy[i] * cs) >> 15;

		s_vtx[i].x = (int16_t)((cx + rx) << 8);
		s_vtx[i].y = (int16_t)((cy + ry) << 8);
		s_vtx[i].z = (int16_t)((int32_t)i * 40 << 8);
		s_vtx[i].pad = 0;
	}
	s_edge[0] = WP3D_EDGE_PACK(0, 1);
	s_edge[1] = WP3D_EDGE_PACK(1, 2);
	s_edge[2] = WP3D_EDGE_PACK(2, 3);
	s_edge[3] = WP3D_EDGE_PACK(3, 0);
	s_edge[4] = WP3D_EDGE_PACK(0, 2);
	memset(s_prt, 0, sizeof(s_prt));
	s_prt[0] = (wp3d_particle_t){ .x = 32 << 8, .y = 32 << 8, .z = 0,
				      .life = 255, .size_seed = 3 };
}

static void make_wp_job(struct wp3d_job *job)
{
	memset(job, 0, sizeof(*job));
	job->dst_pa = ptr_pa32(s_wp);
	job->dst_stride = WP_W * 4u;
	job->dst_cf = WP3D_CF_ARGB8888;
	job->dst_w = WP_W;
	job->dst_h = WP_H;
	job->disp_mode = WP3D_MODE_COLOR_24BIT;
	job->vtx_pa = ptr_pa32(s_vtx);
	job->vtx_count = 4;
	job->edge_pa = ptr_pa32(s_edge);
	job->edge_count = 5;
	job->wire_quota = 5;
	job->prt_pa = ptr_pa32(s_prt);
	job->prt_capacity = 1;
	job->prt_quota = 1;
	/* Must set EN_ATW or yaw/pitch are ignored by RTL */
	job->ctrl_extra = WP3D_CTRL_EN_ATW;
	job->atw_max_px = 20;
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
	printk("mipi M12: VDMASR=%08x\n", sr);
	return (sr & 0x1u) ? -1 : 0;
}

static uint32_t count_wp(void)
{
	uint32_t i, nz = 0;

	sys_cache_data_invd_range(s_wp, sizeof(s_wp));
	for (i = 0; i < WP_W * WP_H; i++) {
		if (s_wp[i] & 0x00ffffffu) {
			nz++;
		}
	}
	return nz;
}

static void compose(const uint8_t *fb)
{
	blit_lv_to_panel(fb);
	blit_wp_scaled();
	sys_cache_data_flush_range(s_panel, sizeof(s_panel));
}

int main(void)
{
	const struct device *ip = DEVICE_DT_GET(FONT_VEC_NODE);
	const struct device *wp = DEVICE_DT_GET(WP3D_NODE);
	const struct device *disp = DEVICE_DT_GET(FB_NODE);
	struct wp3d_job wjob;
	lv_fs_path_ex_t mempath;
	lv_font_t *ft_font;
	lv_obj_t *label;
	lv_style_t style;
	struct display_capabilities caps;
	const uint8_t *fb;
	uint32_t id, ver, i, wp_nz, f;
	int ret;

	printk("*** mipi M12: AuraCore showcase ***\n");

	if (!device_is_ready(ip) || !device_is_ready(wp) ||
	    !device_is_ready(disp)) {
		printk("FAIL: device not ready\n");
		return 1;
	}

	id = font_vec_ip_read_id(ip);
	ver = font_vec_ip_read_ver(ip);
	printk("FVEC ID=%08x VER=%08x\n", id, ver);
	if (id != FONT_VEC_ID_VALUE || ver != FONT_VEC_VER_P1E) {
		printk("FAIL: bad font_vec\n");
		return 1;
	}
	id = wp3d_ip_read_id(wp);
	ver = wp3d_ip_read_ver(wp);
	printk("WP3D ID=%08x VER=%08x\n", id, ver);
	if (id != WP3D_ID_VALUE) {
		printk("FAIL: bad WP3D\n");
		return 1;
	}

	memset(s_panel, 0, sizeof(s_panel));
	for (i = 0; i < PANEL_W * PANEL_H; i++) {
		s_panel[i * 3u + 0u] = BG_R;
		s_panel[i * 3u + 1u] = BG_G;
		s_panel[i * 3u + 2u] = BG_B;
	}
	sys_cache_data_flush_range(s_panel, sizeof(s_panel));
	if (vdma_start() != 0) {
		printk("FAIL: VDMA halted\n");
		return 1;
	}

	display_get_capabilities(disp, &caps);
	fb = display_get_framebuffer(disp);
	if (fb == NULL || caps.x_resolution != LV_W ||
	    caps.y_resolution != LV_H) {
		printk("FAIL: unexpected ram-fb\n");
		return 1;
	}
	if (!lv_is_initialized() || lv_display_get_default() == NULL) {
		printk("FAIL: LVGL\n");
		return 1;
	}

	(void)lv_freetype_init(8);
	ret = font_vec_lv_draw_unit_init();
	if (ret != 0) {
		printk("FAIL: lv draw unit\n");
		return 1;
	}

	lv_fs_make_path_from_buffer(&mempath, LV_FS_MEMFS_LETTER,
				    notosans_sc_subset_ttf,
				    (uint32_t)notosans_sc_subset_ttf_size, "ttf");
	ft_font = lv_freetype_font_create((const char *)&mempath,
					  LV_FREETYPE_FONT_RENDER_MODE_OUTLINE,
					  36, LV_FREETYPE_FONT_STYLE_NORMAL);
	if (ft_font == NULL) {
		printk("FAIL: freetype font\n");
		return 1;
	}

	lv_obj_clean(lv_screen_active());
	lv_obj_set_style_bg_color(lv_screen_active(), lv_color_hex(0x2A4A6E), 0);
	lv_obj_set_style_bg_opa(lv_screen_active(), LV_OPA_COVER, 0);

	lv_style_init(&style);
	lv_style_set_text_font(&style, ft_font);
	lv_style_set_text_color(&style, lv_color_hex(0xE8F0FF));
	lv_style_set_text_align(&style, LV_TEXT_ALIGN_CENTER);

	label = lv_label_create(lv_screen_active());
	lv_obj_add_style(label, &style, 0);
	/* AuraCore + newline + UTF-8 矢量 */
	lv_label_set_text(label, "AuraCore\n\xe7\x9f\xa2\xe9\x87\x8f");
	lv_obj_align(label, LV_ALIGN_TOP_MID, 0, 60);
	lv_obj_invalidate(lv_screen_active());
	lv_refr_now(lv_display_get_default());
	for (i = 0; i < 50u; i++) {
		lv_timer_handler();
		k_msleep(10);
	}

	printk("eval hw=%u blend=%u\n",
	       font_vec_lv_draw_hw_letter_count(),
	       font_vec_lv_draw_layer_blend_count());
	/* AuraCore=8 + 矢量=2 */
	if (font_vec_lv_draw_hw_letter_count() < 10u ||
	    font_vec_lv_draw_layer_blend_count() < 10u) {
		printk("FAIL: need >=10 letters hw=%u blend=%u\n",
		       font_vec_lv_draw_hw_letter_count(),
		       font_vec_lv_draw_layer_blend_count());
		return 1;
	}

	fill_wp_scene(0);
	make_wp_job(&wjob);
	memset(s_wp, 0, sizeof(s_wp));
	sys_cache_data_flush_range(s_vtx, sizeof(s_vtx));
	sys_cache_data_flush_range(s_edge, sizeof(s_edge));
	sys_cache_data_flush_range(s_prt, sizeof(s_prt));
	sys_cache_data_flush_range(s_wp, sizeof(s_wp));
	ret = wp3d_ip_run_poll(wp, &wjob, K_MSEC(3000));
	if (ret != 0) {
		printk("FAIL: wp3d ret=%d\n", ret);
		return 1;
	}
	wp_nz = count_wp();
	printk("mipi M12: wp nz=%u\n", wp_nz);
	if (wp_nz < 30u) {
		printk("FAIL: empty wp3d\n");
		return 1;
	}

	sys_cache_data_invd_range((void *)fb, LV_W * LV_H * 4u);
	compose(fb);
	printk("PASS: mipi M12 auracore on panel\n");

	f = 0;
	while (1) {
		lv_timer_handler();
		fill_wp_scene(f);
		memset(s_wp, 0, sizeof(s_wp));
		wjob.atw_yaw = (int16_t)(((int32_t)(f % 16u) - 8) * 3);
		wjob.atw_pitch = (int16_t)(((int32_t)((f / 2u) % 16u) - 8) * 2);
		sys_cache_data_flush_range(s_vtx, sizeof(s_vtx));
		sys_cache_data_flush_range(s_wp, sizeof(s_wp));
		(void)wp3d_ip_run_poll(wp, &wjob, K_MSEC(2000));
		sys_cache_data_invd_range((void *)fb, LV_W * LV_H * 4u);
		compose(fb);
		f++;
		k_msleep(50);
	}
	return 0;
}
