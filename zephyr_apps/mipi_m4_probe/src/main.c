#include <zephyr/kernel.h>
#include <zephyr/device.h>
#include <zephyr/sys/printk.h>
#include <zephyr/sys/sys_io.h>
#include <zephyr/sys/device_mmio.h>
#include <zephyr/cache.h>
#include <string.h>

#include <wp3d_render_ip.h>
#include <wp3d_regs.h>
#include <wp3d_types.h>

/*
 * M4: panel-aligned WP3D on MIPI.
 * WP3D Q8.8 int16 caps native raster ≈127px — use 120×120 canvas, stretch-blit
 * to full 720×1280 panel, continuous ATW animation.
 */

#define WP3D_NODE     DT_NODELABEL(wp3d)
#define VDMA_PHYS     0x80030000ull
#define VDMA_SIZE     0x10000u

#define PANEL_W       720u
#define PANEL_H       1280u
#define PANEL_BPP     3u
#define PANEL_STRIDE  (PANEL_W * PANEL_BPP)
#define PANEL_BYTES   (PANEL_STRIDE * PANEL_H)

/* Max useful under Q8.8 int16 (~127) */
#define WP_W          120u
#define WP_H          120u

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

static void panel_fill(uint8_t r, uint8_t g, uint8_t b)
{
	uint32_t i;

	for (i = 0; i < PANEL_W * PANEL_H; i++) {
		s_panel[i * 3u + 0u] = r;
		s_panel[i * 3u + 1u] = g;
		s_panel[i * 3u + 2u] = b;
	}
}

/* Stretch WP canvas to full panel (nearest) */
static void blit_wp_stretch(void)
{
	uint32_t x, y;

	sys_cache_data_invd_range(s_wp, sizeof(s_wp));
	for (y = 0; y < PANEL_H; y++) {
		uint32_t sy = (y * WP_H) / PANEL_H;
		uint32_t row = sy * WP_W;

		for (x = 0; x < PANEL_W; x++) {
			uint32_t sx = (x * WP_W) / PANEL_W;
			uint32_t argb = s_wp[row + sx];
			uint32_t off = y * PANEL_STRIDE + x * 3u;

			if ((argb & 0x00ffffffu) == 0u) {
				continue;
			}
			s_panel[off + 0u] = (uint8_t)((argb >> 16) & 0xffu);
			s_panel[off + 1u] = (uint8_t)((argb >> 8) & 0xffu);
			s_panel[off + 2u] = (uint8_t)(argb & 0xffu);
		}
	}
	sys_cache_data_flush_range(s_panel, sizeof(s_panel));
}

static void fill_scene(void)
{
	/* Stay within Q8.8 int16 (~0..120) */
	s_vtx[0] = (wp3d_vertex_t){ .x = 12 << 8, .y = 12 << 8, .z = 0, .pad = 0 };
	s_vtx[1] = (wp3d_vertex_t){ .x = 108 << 8, .y = 12 << 8, .z = 40 << 8, .pad = 0 };
	s_vtx[2] = (wp3d_vertex_t){ .x = 108 << 8, .y = 108 << 8, .z = 80 << 8, .pad = 0 };
	s_vtx[3] = (wp3d_vertex_t){ .x = 12 << 8, .y = 108 << 8, .z = 120 << 8, .pad = 0 };
	s_edge[0] = WP3D_EDGE_PACK(0, 1);
	s_edge[1] = WP3D_EDGE_PACK(1, 2);
	s_edge[2] = WP3D_EDGE_PACK(2, 3);
	s_edge[3] = WP3D_EDGE_PACK(3, 0);
	s_edge[4] = WP3D_EDGE_PACK(0, 2);
	s_edge[5] = WP3D_EDGE_PACK(1, 3);

	memset(s_prt, 0, sizeof(s_prt));
	s_prt[0] = (wp3d_particle_t){ .x = 60 << 8, .y = 60 << 8, .z = 0,
				      .life = 255, .size_seed = 4 };
	s_prt[1] = (wp3d_particle_t){ .x = 36 << 8, .y = 40 << 8, .z = 50 << 8,
				      .life = 255, .size_seed = 3 };
	s_prt[2] = (wp3d_particle_t){ .x = 84 << 8, .y = 80 << 8, .z = 30 << 8,
				      .life = 255, .size_seed = 3 };
}

static void make_job(struct wp3d_job *job)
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
	job->edge_count = 6;
	job->wire_quota = 6;
	job->prt_pa = ptr_pa32(s_prt);
	job->prt_capacity = 3;
	job->prt_quota = 3;
	job->atw_max_px = 40;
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
	printk("mipi M4: VDMASR=%08x\n", sr);
	return (sr & 0x1u) ? -1 : 0;
}

static void flush_scene(void)
{
	sys_cache_data_flush_range(s_vtx, sizeof(s_vtx));
	sys_cache_data_flush_range(s_edge, sizeof(s_edge));
	sys_cache_data_flush_range(s_prt, sizeof(s_prt));
	sys_cache_data_flush_range(s_wp, sizeof(s_wp));
}

int main(void)
{
	const struct device *dev = DEVICE_DT_GET(WP3D_NODE);
	struct wp3d_job job;
	uint32_t id, ver, nz, f, i;
	int ret;

	printk("*** mipi M4: panel-aligned WP3D ***\n");

	if (!device_is_ready(dev)) {
		printk("FAIL: wp3d not ready\n");
		return 1;
	}
	id = wp3d_ip_read_id(dev);
	ver = wp3d_ip_read_ver(dev);
	printk("WP3D ID=%08x VER=%08x canvas=%ux%u -> panel %ux%u\n",
	       id, ver, WP_W, WP_H, PANEL_W, PANEL_H);
	if (id != WP3D_ID_VALUE) {
		printk("FAIL: bad WP3D ID\n");
		return 1;
	}

	panel_fill(0x04, 0x08, 0x14);
	sys_cache_data_flush_range(s_panel, sizeof(s_panel));
	if (vdma_start() != 0) {
		printk("FAIL: mipi M4 VDMA halted\n");
		return 1;
	}

	fill_scene();
	make_job(&job);

	for (f = 0; f < 4u; f++) {
		memset(s_wp, 0, sizeof(s_wp));
		job.atw_yaw = (int16_t)((int32_t)f * 300 - 450);
		job.atw_pitch = (int16_t)((int32_t)f * 80 - 120);
		flush_scene();
		ret = wp3d_ip_run_poll(dev, &job, K_MSEC(3000));
		if (ret != 0) {
			printk("FAIL: wp3d frame %u ret=%d\n", f, ret);
			return 1;
		}
		panel_fill(0x04, 0x08, 0x14);
		blit_wp_stretch();
		k_msleep(40);
	}

	nz = 0;
	sys_cache_data_invd_range(s_wp, sizeof(s_wp));
	for (i = 0; i < WP_W * WP_H; i++) {
		if (s_wp[i] & 0x00ffffffu) {
			nz++;
		}
	}
	printk("mipi M4: wp nz=%u\n", nz);
	if (nz < 50u) {
		printk("FAIL: mipi M4 empty render\n");
		return 1;
	}

	printk("PASS: mipi M4 wp3d on panel\n");

	f = 0;
	while (1) {
		memset(s_wp, 0, sizeof(s_wp));
		job.atw_yaw = (int16_t)(((int32_t)(f % 40u) - 20) * 40);
		job.atw_pitch = (int16_t)(((int32_t)((f / 2u) % 30u) - 15) * 20);
		flush_scene();
		(void)wp3d_ip_run_poll(dev, &job, K_MSEC(2000));
		panel_fill(0x04, 0x08, 0x14);
		blit_wp_stretch();
		f++;
		k_msleep(30);
	}
	return 0;
}
