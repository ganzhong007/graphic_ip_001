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
 * M3: panel RGB888 FB → axi_vdma @0x80030000, WP3D wireframe blit onto panel.
 * Expect dark background + scaled WP3D square (not M2 full-screen bars).
 */

#define WP3D_NODE     DT_NODELABEL(wp3d)
#define VDMA_PHYS     0x80030000ull
#define VDMA_SIZE     0x10000u

#define PANEL_W       720u
#define PANEL_H       1280u
#define PANEL_BPP     3u
#define PANEL_STRIDE  (PANEL_W * PANEL_BPP)
#define PANEL_BYTES   (PANEL_STRIDE * PANEL_H)

#define WP_W          64u
#define WP_H          64u
#define SCALE         8u
#define BLIT_W        (WP_W * SCALE) /* 512 */
#define BLIT_H        (WP_H * SCALE)
#define BLIT_X0       ((PANEL_W - BLIT_W) / 2u)
#define BLIT_Y0       ((PANEL_H - BLIT_H) / 2u)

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

static void blit_wp_scaled(void)
{
	uint32_t x, y;

	sys_cache_data_invd_range(s_wp, sizeof(s_wp));
	for (y = 0; y < BLIT_H; y++) {
		for (x = 0; x < BLIT_W; x++) {
			uint32_t sx = x / SCALE;
			uint32_t sy = y / SCALE;
			uint32_t argb = s_wp[sy * WP_W + sx];
			uint8_t r = (uint8_t)((argb >> 16) & 0xffu);
			uint8_t g = (uint8_t)((argb >> 8) & 0xffu);
			uint8_t b = (uint8_t)(argb & 0xffu);
			uint32_t dx = BLIT_X0 + x;
			uint32_t dy = BLIT_Y0 + y;
			uint32_t off = dy * PANEL_STRIDE + dx * 3u;

			/* keep background where WP3D wrote black/empty */
			if ((argb & 0x00ffffffu) == 0u) {
				continue;
			}
			s_panel[off + 0u] = r;
			s_panel[off + 1u] = g;
			s_panel[off + 2u] = b;
		}
	}
	sys_cache_data_flush_range(s_panel, sizeof(s_panel));
}

static void fill_scene(void)
{
	s_vtx[0] = (wp3d_vertex_t){ .x = 8 << 8, .y = 8 << 8, .z = 0, .pad = 0 };
	s_vtx[1] = (wp3d_vertex_t){ .x = 56 << 8, .y = 8 << 8, .z = 40 << 8, .pad = 0 };
	s_vtx[2] = (wp3d_vertex_t){ .x = 56 << 8, .y = 56 << 8, .z = 80 << 8, .pad = 0 };
	s_vtx[3] = (wp3d_vertex_t){ .x = 8 << 8, .y = 56 << 8, .z = 120 << 8, .pad = 0 };
	s_edge[0] = WP3D_EDGE_PACK(0, 1);
	s_edge[1] = WP3D_EDGE_PACK(1, 2);
	s_edge[2] = WP3D_EDGE_PACK(2, 3);
	s_edge[3] = WP3D_EDGE_PACK(3, 0);
	memset(s_prt, 0, sizeof(s_prt));
	s_prt[0] = (wp3d_particle_t){ .x = 32 << 8, .y = 32 << 8, .z = 0,
				      .life = 255, .size_seed = 2 };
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
	job->edge_count = 4;
	job->wire_quota = 4;
	job->prt_pa = ptr_pa32(s_prt);
	job->prt_capacity = 1;
	job->prt_quota = 1;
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
	printk("mipi M3: VDMASR=%08x\n", sr);
	return (sr & 0x1u) ? -1 : 0;
}

int main(void)
{
	const struct device *dev = DEVICE_DT_GET(WP3D_NODE);
	struct wp3d_job job;
	uint32_t id, ver, nz, f;
	int ret;

	printk("*** mipi M3: panel FB + WP3D blit ***\n");

	if (!device_is_ready(dev)) {
		printk("FAIL: wp3d not ready\n");
		return 1;
	}
	id = wp3d_ip_read_id(dev);
	ver = wp3d_ip_read_ver(dev);
	printk("WP3D ID=%08x VER=%08x\n", id, ver);
	if (id != WP3D_ID_VALUE) {
		printk("FAIL: bad WP3D ID\n");
		return 1;
	}

	/* Dark navy — distinct from M2 rainbow bars */
	panel_fill(0x08, 0x10, 0x28);
	sys_cache_data_flush_range(s_panel, sizeof(s_panel));

	if (vdma_start() != 0) {
		printk("FAIL: mipi M3 VDMA halted\n");
		return 1;
	}
	printk("mipi M3: VDMA circulating panel FB\n");

	fill_scene();
	make_job(&job);

	for (f = 0; f < 8u; f++) {
		memset(s_wp, 0, sizeof(s_wp));
		job.atw_yaw = (int16_t)((int32_t)f * 200 - 700);
		job.atw_pitch = 0;
		job.atw_max_px = 20;
		sys_cache_data_flush_range(s_vtx, sizeof(s_vtx));
		sys_cache_data_flush_range(s_edge, sizeof(s_edge));
		sys_cache_data_flush_range(s_prt, sizeof(s_prt));
		sys_cache_data_flush_range(s_wp, sizeof(s_wp));

		ret = wp3d_ip_run_poll(dev, &job, K_MSEC(2000));
		if (ret != 0) {
			printk("FAIL: wp3d frame %u ret=%d\n", f, ret);
			return 1;
		}

		/* refresh bg then blit so ATW motion is visible */
		panel_fill(0x08, 0x10, 0x28);
		blit_wp_scaled();
		k_msleep(80);
	}

	sys_cache_data_invd_range(s_wp, sizeof(s_wp));
	nz = 0;
	for (f = 0; f < WP_W * WP_H; f++) {
		if (s_wp[f] & 0x00ffffffu) {
			nz++;
		}
	}
	printk("mipi M3: wp nz=%u blit=%ux%u@(%u,%u)\n", nz, BLIT_W, BLIT_H,
	       BLIT_X0, BLIT_Y0);
	if (nz < 10u) {
		printk("FAIL: mipi M3 empty WP3D fb\n");
		return 1;
	}

	printk("PASS: mipi M3 fb on panel\n");
	while (1) {
		k_msleep(1000);
	}
	return 0;
}
