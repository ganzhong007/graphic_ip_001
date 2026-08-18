#include <zephyr/kernel.h>
#include <zephyr/device.h>
#include <zephyr/sys/printk.h>
#include <zephyr/sys/sys_io.h>
#include <zephyr/sys/device_mmio.h>
#include <zephyr/cache.h>
#include <string.h>

#include <font_vec_ip.h>
#include <font_vec_draw.h>
#include <font_vec_ft_outline.h>
#include <font_vec_regs.h>
#include <font_vec_seg.h>

#include <wp3d_render_ip.h>
#include <wp3d_regs.h>
#include <wp3d_types.h>

/*
 * M5: font_vec glyph 'A' + WP3D wireframe on MIPI panel (same M2 bit).
 */

#define FONT_VEC_NODE DT_NODELABEL(font_vec)
#define WP3D_NODE     DT_NODELABEL(wp3d)
#define VDMA_PHYS     0x80030000ull
#define VDMA_SIZE     0x10000u

#define PANEL_W       720u
#define PANEL_H       1280u
#define PANEL_BPP     3u
#define PANEL_STRIDE  (PANEL_W * PANEL_BPP)
#define PANEL_BYTES   (PANEL_STRIDE * PANEL_H)

/* font_vec IP MAX_DIM=64 — larger dst clips feet off the glyph */
#define FV_W          64u
#define FV_H          64u
#define FV_SCALE      9u
#define FV_BLIT_W     (FV_W * FV_SCALE) /* 576 */
#define FV_BLIT_H     (FV_H * FV_SCALE)
#define FV_X0         ((PANEL_W - FV_BLIT_W) / 2u)
#define FV_Y0         140u

#define WP_W          64u
#define WP_H          64u
#define WP_SCALE      4u
#define WP_BLIT_W     (WP_W * WP_SCALE) /* 256 */
#define WP_BLIT_H     (WP_H * WP_SCALE)
#define WP_X0         ((PANEL_W - WP_BLIT_W) / 2u)
#define WP_Y0         900u

#define SEG_MAX       64u
#define FLAT_TOL      0x40u

#define MM2S_VDMACR           0x00u
#define MM2S_VDMASR           0x04u
#define MM2S_VSIZE            0x50u
#define MM2S_HSIZE            0x54u
#define MM2S_FRMDLY_STRIDE    0x58u
#define MM2S_START_ADDRESS    0x5Cu

static uint8_t s_panel[PANEL_BYTES] __aligned(64);
static uint8_t s_a8[FV_W * FV_H] __aligned(64);
static font_vec_seg_t s_segs[SEG_MAX] __aligned(64);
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

static void panel_fill(uint8_t r, uint8_t g, uint8_t b)
{
	uint32_t i;

	for (i = 0; i < PANEL_W * PANEL_H; i++) {
		s_panel[i * 3u + 0u] = r;
		s_panel[i * 3u + 1u] = g;
		s_panel[i * 3u + 2u] = b;
	}
}

static uint8_t blend_chan(uint8_t fg, uint8_t bg, uint8_t a)
{
	return (uint8_t)(((uint16_t)fg * a + (uint16_t)bg * (255u - a) + 127u) /
			 255u);
}

/* Nearest-scale A8 → panel RGB888 (warm white) */
static void blit_a8_scaled(void)
{
	uint32_t x, y;

	for (y = 0; y < FV_BLIT_H; y++) {
		uint32_t sy = y / FV_SCALE;
		uint32_t py = FV_Y0 + y;

		for (x = 0; x < FV_BLIT_W; x++) {
			uint32_t sx = x / FV_SCALE;
			uint8_t a = s_a8[sy * FV_W + sx];
			uint32_t px = FV_X0 + x;
			uint32_t off;
			uint8_t br, bg, bb;

			if (a == 0u || a == FONT_VEC_A8_UNINIT) {
				continue;
			}
			off = py * PANEL_STRIDE + px * 3u;
			br = s_panel[off + 0u];
			bg = s_panel[off + 1u];
			bb = s_panel[off + 2u];
			s_panel[off + 0u] = blend_chan(0xe8u, br, a);
			s_panel[off + 1u] = blend_chan(0xf0u, bg, a);
			s_panel[off + 2u] = blend_chan(0xffu, bb, a);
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

static void fill_wp_scene(void)
{
	s_vtx[0] = (wp3d_vertex_t){ .x = 8 << 8, .y = 8 << 8, .z = 0, .pad = 0 };
	s_vtx[1] = (wp3d_vertex_t){ .x = 56 << 8, .y = 8 << 8, .z = 40 << 8, .pad = 0 };
	s_vtx[2] = (wp3d_vertex_t){ .x = 56 << 8, .y = 56 << 8, .z = 80 << 8, .pad = 0 };
	s_vtx[3] = (wp3d_vertex_t){ .x = 8 << 8, .y = 56 << 8, .z = 120 << 8, .pad = 0 };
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
	job->atw_max_px = 24;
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
	printk("mipi M5: VDMASR=%08x\n", sr);
	return (sr & 0x1u) ? -1 : 0;
}

static uint32_t count_a8(void)
{
	uint32_t i, nz = 0;

	for (i = 0; i < FV_W * FV_H; i++) {
		uint8_t a = s_a8[i];

		if (a != 0u && a != FONT_VEC_A8_UNINIT) {
			nz++;
		}
	}
	return nz;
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

int main(void)
{
	const struct device *fv = DEVICE_DT_GET(FONT_VEC_NODE);
	const struct device *wp = DEVICE_DT_GET(WP3D_NODE);
	struct wp3d_job wjob;
	uint32_t id, ver, seg_n, a8_nz, wp_nz, f;
	int ret;

	printk("*** mipi M5: font_vec + WP3D on panel ***\n");

	if (!device_is_ready(fv) || !device_is_ready(wp)) {
		printk("FAIL: device not ready fv=%d wp=%d\n",
		       device_is_ready(fv), device_is_ready(wp));
		return 1;
	}

	id = font_vec_ip_read_id(fv);
	ver = font_vec_ip_read_ver(fv);
	printk("FVEC ID=%08x VER=%08x\n", id, ver);
	if (id != FONT_VEC_ID_VALUE || ver != FONT_VEC_VER_P1E) {
		printk("FAIL: bad font_vec ID/VER\n");
		return 1;
	}

	id = wp3d_ip_read_id(wp);
	ver = wp3d_ip_read_ver(wp);
	printk("WP3D ID=%08x VER=%08x\n", id, ver);
	if (id != WP3D_ID_VALUE) {
		printk("FAIL: bad WP3D ID\n");
		return 1;
	}

	panel_fill(0x04, 0x08, 0x14);
	sys_cache_data_flush_range(s_panel, sizeof(s_panel));
	if (vdma_start() != 0) {
		printk("FAIL: mipi M5 VDMA halted\n");
		return 1;
	}

	seg_n = font_vec_glyph_A_build_segs(s_segs, SEG_MAX, FV_W, FV_H);
	printk("mipi M5: glyph A segs=%u\n", seg_n);
	if (seg_n == 0u) {
		printk("FAIL: no glyph segs\n");
		return 1;
	}

	memset(s_a8, FONT_VEC_A8_UNINIT, sizeof(s_a8));
	ret = font_vec_draw_a8(fv, s_segs, seg_n, s_a8, FV_W, FV_H, FV_W,
			       FONT_VEC_AA_4X, 255u, FLAT_TOL, K_MSEC(3000));
	if (ret != 0) {
		printk("FAIL: font_vec_draw_a8 ret=%d\n", ret);
		return 1;
	}
	a8_nz = count_a8();
	printk("mipi M5: a8 nz=%u\n", a8_nz);
	if (a8_nz < 50u) {
		printk("FAIL: empty glyph\n");
		return 1;
	}

	fill_wp_scene();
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
	printk("mipi M5: wp nz=%u\n", wp_nz);
	if (wp_nz < 30u) {
		printk("FAIL: empty wp3d\n");
		return 1;
	}

	panel_fill(0x04, 0x08, 0x14);
	blit_a8_scaled();
	blit_wp_scaled();
	sys_cache_data_flush_range(s_panel, sizeof(s_panel));

	printk("PASS: mipi M5 font_vec+wp3d on panel\n");

	f = 0;
	while (1) {
		memset(s_wp, 0, sizeof(s_wp));
		wjob.atw_yaw = (int16_t)(((int32_t)(f % 40u) - 20) * 40);
		wjob.atw_pitch = (int16_t)(((int32_t)((f / 2u) % 30u) - 15) * 20);
		sys_cache_data_flush_range(s_wp, sizeof(s_wp));
		(void)wp3d_ip_run_poll(wp, &wjob, K_MSEC(2000));

		panel_fill(0x04, 0x08, 0x14);
		blit_a8_scaled();
		blit_wp_scaled();
		sys_cache_data_flush_range(s_panel, sizeof(s_panel));
		f++;
		k_msleep(30);
	}
	return 0;
}
