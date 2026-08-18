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
 * M14: render docs/assets/brain_model_frame.png with WP3D.
 *
 * Hardware limits (current bit): MAX_V/E/P=16 per START, Q8.8 screen ≈0..127.
 * Software builds contour rings + cube + grid + dots, submits batches of 16,
 * composites into one 120×120 ARGB canvas, then scale-blits to 720×1280.
 */

#define WP3D_NODE    DT_NODELABEL(wp3d)
#define VDMA_PHYS    0x80030000ull
#define VDMA_SIZE    0x10000u

#define PANEL_W      720u
#define PANEL_H      1280u
#define PANEL_BPP    3u
#define PANEL_STRIDE (PANEL_W * PANEL_BPP)
#define PANEL_BYTES  (PANEL_STRIDE * PANEL_H)

#define WP_W         120u
#define WP_H         120u
#define SCALE        6u
#define BLIT_W       (WP_W * SCALE)
#define BLIT_H       (WP_H * SCALE)
#define BLIT_X0      ((PANEL_W - BLIT_W) / 2u)
#define BLIT_Y0      ((PANEL_H - BLIT_H) / 2u)

#define BATCH        16u
#define N_SLICE      16u
#define N_RING       12u
#define N_GRID       5u
/* Half-extent chosen so cube+brain stay in 8..111 for all yaw (no endpoint clamp). */
#define CUBE         32

#define CX           60
#define CY           62

#define MM2S_VDMACR        0x00u
#define MM2S_VDMASR        0x04u
#define MM2S_VSIZE         0x50u
#define MM2S_HSIZE         0x54u
#define MM2S_FRMDLY_STRIDE 0x58u
#define MM2S_START_ADDRESS 0x5Cu

static uint8_t s_panel[PANEL_BYTES] __aligned(64);
static uint32_t s_wp[WP_W * WP_H] __aligned(64);
static wp3d_vertex_t s_vtx[BATCH] __aligned(64);
static wp3d_edge_t s_edge[BATCH] __aligned(64);
static wp3d_particle_t s_prt[BATCH] __aligned(64);
static mm_reg_t s_vdma;

/* sin(n * 360/64 °) in Q15 */
static const int16_t k_sin64[64] = {
	0,     3212,  6393,  9512,  12540, 15446, 18204, 20787,
	23170, 25329, 27245, 28898, 30273, 31356, 32137, 32609,
	32767, 32609, 32137, 31356, 30273, 28898, 27245, 25329,
	23170, 20787, 18204, 15446, 12540, 9512,  6393,  3212,
	0,     -3212, -6393, -9512, -12540, -15446, -18204, -20787,
	-23170, -25329, -27245, -28898, -30273, -31356, -32137, -32609,
	-32767, -32609, -32137, -31356, -30273, -28898, -27245, -25329,
	-23170, -20787, -18204, -15446, -12540, -9512,  -6393,  -3212
};

static int16_t isin(uint32_t a)
{
	return k_sin64[a & 63u];
}

static int16_t icos(uint32_t a)
{
	return k_sin64[(a + 16u) & 63u];
}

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

static void project(int32_t x, int32_t y, int32_t z, uint32_t yaw,
		    int32_t *px, int32_t *py, int32_t *pz)
{
	int32_t cs = icos(yaw);
	int32_t sn = isin(yaw);
	int32_t x1 = (x * cs - z * sn) >> 15;
	int32_t z1 = (x * sn + z * cs) >> 15;
	int32_t y1 = (y * 7) >> 3;
	int32_t zq;

	*px = CX + x1 + (z1 >> 1);
	*py = CY - y1 + (z1 >> 2);
	zq = 40 + (z1 + 50);
	if (zq < 0) {
		zq = 0;
	}
	if (zq > 200) {
		zq = 200;
	}
	*pz = zq;
}

/* Liang–Barsky against [2,117]². z in same units, interpolated. Returns 0 if out. */
static int clip_xy(int32_t *x0, int32_t *y0, int32_t *z0,
		   int32_t *x1, int32_t *y1, int32_t *z1)
{
	const int32_t minv = 2, maxv = 117;
	int32_t dx = *x1 - *x0;
	int32_t dy = *y1 - *y0;
	int32_t dz = *z1 - *z0;
	int32_t t0 = 0;
	int32_t t1 = 65536;
	int32_t p[4] = { -dx, dx, -dy, dy };
	int32_t q[4] = { *x0 - minv, maxv - *x0, *y0 - minv, maxv - *y0 };
	int i;

	for (i = 0; i < 4; i++) {
		if (p[i] == 0) {
			if (q[i] < 0) {
				return 0;
			}
		} else {
			int32_t t = (int32_t)(((int64_t)q[i] << 16) / p[i]);

			if (p[i] < 0) {
				if (t > t1) {
					return 0;
				}
				if (t > t0) {
					t0 = t;
				}
			} else {
				if (t < t0) {
					return 0;
				}
				if (t < t1) {
					t1 = t;
				}
			}
		}
	}
	if (t1 < 65536) {
		*x1 = *x0 + (int32_t)(((int64_t)dx * t1) >> 16);
		*y1 = *y0 + (int32_t)(((int64_t)dy * t1) >> 16);
		*z1 = *z0 + (int32_t)(((int64_t)dz * t1) >> 16);
	}
	if (t0 > 0) {
		*x0 = *x0 + (int32_t)(((int64_t)dx * t0) >> 16);
		*y0 = *y0 + (int32_t)(((int64_t)dy * t0) >> 16);
		*z0 = *z0 + (int32_t)(((int64_t)dz * t0) >> 16);
	}
	return 1;
}

static void pack_vtx(uint32_t i, int32_t px, int32_t py, int32_t pz)
{
	s_vtx[i].x = (int16_t)(px << 8);
	s_vtx[i].y = (int16_t)(py << 8);
	s_vtx[i].z = (int16_t)(pz << 8);
	s_vtx[i].pad = 0;
}

static int emit_edge(uint32_t slot, int32_t x0, int32_t y0, int32_t z0,
		     int32_t x1, int32_t y1, int32_t z1)
{
	if (!clip_xy(&x0, &y0, &z0, &x1, &y1, &z1)) {
		return 0;
	}
	pack_vtx(slot * 2u, x0, y0, z0);
	pack_vtx(slot * 2u + 1u, x1, y1, z1);
	s_edge[slot] = WP3D_EDGE_PACK((uint16_t)(slot * 2u),
				      (uint16_t)(slot * 2u + 1u));
	return 1;
}

static void job_dst(struct wp3d_job *job)
{
	memset(job, 0, sizeof(*job));
	job->dst_pa = ptr_pa32(s_wp);
	job->dst_stride = WP_W * 4u;
	job->dst_cf = WP3D_CF_ARGB8888;
	job->dst_w = WP_W;
	job->dst_h = WP_H;
	job->disp_mode = WP3D_MODE_MONO_4BIT;
}

static int run_wire(const struct device *dev, uint32_t nv, uint32_t ne,
		    uint32_t glow)
{
	struct wp3d_job job;

	job_dst(&job);
	job.vtx_pa = ptr_pa32(s_vtx);
	job.vtx_count = nv;
	job.edge_pa = ptr_pa32(s_edge);
	job.edge_count = ne;
	job.wire_quota = ne;
	job.glow_radius = glow;
	sys_cache_data_flush_range(s_vtx, sizeof(s_vtx));
	sys_cache_data_flush_range(s_edge, sizeof(s_edge));
	return wp3d_ip_run_poll(dev, &job, K_MSEC(3000));
}

static int run_pts(const struct device *dev, uint32_t np, uint32_t glow)
{
	struct wp3d_job job;

	job_dst(&job);
	job.prt_pa = ptr_pa32(s_prt);
	job.prt_capacity = np;
	job.prt_quota = np;
	job.glow_radius = glow;
	sys_cache_data_flush_range(s_prt, sizeof(s_prt));
	return wp3d_ip_run_poll(dev, &job, K_MSEC(3000));
}

static int submit_cube_sel(const struct device *dev, uint32_t yaw, int near)
{
	const int32_t c = CUBE;
	const int32_t p[8][3] = {
		{ -c, -c, -c }, { c, -c, -c }, { c, c, -c }, { -c, c, -c },
		{ -c, -c,  c }, { c, -c,  c }, { c, c,  c }, { -c, c,  c },
	};
	const uint8_t e[12][2] = {
		{ 0, 1 }, { 1, 2 }, { 2, 3 }, { 3, 0 },
		{ 4, 5 }, { 5, 6 }, { 6, 7 }, { 7, 4 },
		{ 0, 4 }, { 1, 5 }, { 2, 6 }, { 3, 7 },
	};
	int32_t px[8], py[8], pz[8], zavg[12];
	int32_t med;
	uint32_t i, n, kept;
	int32_t tmp[12];

	for (i = 0; i < 8u; i++) {
		project(p[i][0], p[i][1], p[i][2], yaw, &px[i], &py[i], &pz[i]);
	}
	for (i = 0; i < 12u; i++) {
		zavg[i] = (pz[e[i][0]] + pz[e[i][1]]) / 2;
		tmp[i] = zavg[i];
	}
	/* 12-element median */
	for (i = 0; i < 12u; i++) {
		uint32_t j;
		int32_t t;

		for (j = i + 1u; j < 12u; j++) {
			if (tmp[j] < tmp[i]) {
				t = tmp[i];
				tmp[i] = tmp[j];
				tmp[j] = t;
			}
		}
	}
	med = (tmp[5] + tmp[6]) / 2;
	n = 0;
	for (i = 0; i < 12u; i++) {
		int is_near = (zavg[i] < med);

		if (is_near != near) {
			continue;
		}
		if (n >= 8u) {
			break;
		}
		kept = emit_edge(n, px[e[i][0]], py[e[i][0]], pz[e[i][0]],
				 px[e[i][1]], py[e[i][1]], pz[e[i][1]]);
		if (kept) {
			n++;
		}
	}
	if (n == 0u) {
		return 0;
	}
	return run_wire(dev, n * 2u, n, 0);
}

static int submit_grid(const struct device *dev, uint32_t yaw)
{
	const int32_t c = CUBE;
	const int32_t y = -c;
	uint32_t i, n;
	int ret;

	n = 0;
	for (i = 0; i < N_GRID; i++) {
		int32_t z = -c + (int32_t)i * (2 * c) / (int32_t)(N_GRID - 1u);
		int32_t x0, y0, z0, x1, y1, z1;

		project(-c, y, z, yaw, &x0, &y0, &z0);
		project(c, y, z, yaw, &x1, &y1, &z1);
		if (emit_edge(n, x0, y0, z0, x1, y1, z1)) {
			n++;
		}
	}
	ret = run_wire(dev, n * 2u, n, 0);
	if (ret) {
		return ret;
	}

	n = 0;
	for (i = 0; i < N_GRID; i++) {
		int32_t x = -c + (int32_t)i * (2 * c) / (int32_t)(N_GRID - 1u);
		int32_t x0, y0, z0, x1, y1, z1;

		project(x, y, -c, yaw, &x0, &y0, &z0);
		project(x, y, c, yaw, &x1, &y1, &z1);
		if (emit_edge(n, x0, y0, z0, x1, y1, z1)) {
			n++;
		}
	}
	return run_wire(dev, n * 2u, n, 0);
}

static int submit_brain(const struct device *dev, uint32_t yaw, uint32_t *edges_out)
{
	uint32_t s, k;
	uint32_t edges = 0;
	int ret;

	for (s = 0; s < N_SLICE; s++) {
		int16_t env = isin((s * 32u) / (N_SLICE - 1u));
		int32_t rx = 5 + (24 * (int32_t)env) / 32767;
		int32_t rz = 4 + (18 * (int32_t)env) / 32767;
		int32_t y = -24 + (int32_t)s * 48 / (int32_t)(N_SLICE - 1u);
		int32_t zbias = ((int32_t)s - 6) * 1;
		int32_t bx[N_RING], by[N_RING], bz[N_RING];
		uint32_t n = 0;

		if (env < 2500 && (s == 0u || s == (N_SLICE - 1u))) {
			continue;
		}
		for (k = 0; k < N_RING; k++) {
			uint32_t a = (k * 64u) / N_RING;
			int32_t cs = icos(a);
			int32_t sn = isin(a);
			int32_t ac = cs >= 0 ? cs : -cs;
			int32_t cleft = 150 + (ac * 106) / 32767;
			int32_t wrinkle = 256 + (isin(a * 3u) / 400);
			int32_t x = (((rx * cs) / 32767) * cleft) / 256;
			int32_t z = (((rz * sn) / 32767) * wrinkle) / 256 + zbias;

			project(x, y, z, yaw, &bx[k], &by[k], &bz[k]);
		}
		for (k = 0; k < N_RING; k++) {
			uint32_t k1 = (k + 1u) % N_RING;

			if (emit_edge(n, bx[k], by[k], bz[k], bx[k1], by[k1],
				      bz[k1])) {
				n++;
			}
			if (n == 8u) {
				ret = run_wire(dev, n * 2u, n, 1);
				if (ret) {
					return ret;
				}
				edges += n;
				n = 0;
			}
		}
		if (n > 0u) {
			ret = run_wire(dev, n * 2u, n, 1);
			if (ret) {
				return ret;
			}
			edges += n;
		}
	}
	*edges_out = edges;
	return 0;
}

static int submit_dots(const struct device *dev, uint32_t yaw)
{
	uint32_t i, n = 0;

	for (i = 0; i < BATCH; i++) {
		uint32_t sl = 2u + (i * (N_SLICE - 4u)) / BATCH;
		int16_t env = isin((sl * 32u) / (N_SLICE - 1u));
		int32_t rx = 5 + (22 * (int32_t)env) / 32767;
		int32_t rz = 4 + (16 * (int32_t)env) / 32767;
		int32_t y = -24 + (int32_t)sl * 48 / (int32_t)(N_SLICE - 1u);
		uint32_t a = (i * 7u + 3u) & 63u;
		int32_t cs = icos(a);
		int32_t sn = isin(a);
		int32_t ac = cs >= 0 ? cs : -cs;
		int32_t cleft = 150 + (ac * 106) / 32767;
		int32_t x = (((rx * cs) / 32767) * cleft) / 256;
		int32_t z = ((rz * sn) / 32767) + ((int32_t)sl - 6);
		int32_t px, py, pz;

		project(x, y, z, yaw, &px, &py, &pz);
		if (px < 2 || px > 117 || py < 2 || py > 117) {
			continue;
		}
		s_prt[n].x = (int16_t)(px << 8);
		s_prt[n].y = (int16_t)(py << 8);
		s_prt[n].z = (int16_t)(pz << 8);
		s_prt[n].life = 255;
		s_prt[n].size_seed = (uint8_t)(1u + (i & 1u));
		n++;
	}
	if (n == 0u) {
		return 0;
	}
	return run_pts(dev, n, 1);
}

static int render_frame(const struct device *dev, uint32_t yaw, uint32_t *edges)
{
	int ret;

	memset(s_wp, 0, sizeof(s_wp));
	sys_cache_data_flush_range(s_wp, sizeof(s_wp));

	/* Far cube + floor, then brain, then near cube (painter; IP has no Z-buf). */
	ret = submit_cube_sel(dev, yaw, 0);
	if (ret) {
		return ret;
	}
	ret = submit_grid(dev, yaw);
	if (ret) {
		return ret;
	}
	ret = submit_brain(dev, yaw, edges);
	if (ret) {
		return ret;
	}
	ret = submit_dots(dev, yaw);
	if (ret) {
		return ret;
	}
	return submit_cube_sel(dev, yaw, 1);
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

static void blit_wp(void)
{
	uint32_t x, y;

	sys_cache_data_invd_range(s_wp, sizeof(s_wp));
	for (y = 0; y < BLIT_H; y++) {
		uint32_t sy = y / SCALE;
		uint32_t py = BLIT_Y0 + y;
		uint32_t row = sy * WP_W;

		for (x = 0; x < BLIT_W; x++) {
			uint32_t sx = x / SCALE;
			uint32_t argb = s_wp[row + sx];
			uint32_t px = BLIT_X0 + x;
			uint32_t off = py * PANEL_STRIDE + px * 3u;

			if ((argb & 0x00ffffffu) == 0u) {
				s_panel[off + 0u] = 0x05;
				s_panel[off + 1u] = 0x08;
				s_panel[off + 2u] = 0x0c;
			} else {
				s_panel[off + 0u] = (uint8_t)((argb >> 16) & 0xffu);
				s_panel[off + 1u] = (uint8_t)((argb >> 8) & 0xffu);
				s_panel[off + 2u] = (uint8_t)(argb & 0xffu);
			}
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
	printk("mipi M14: VDMASR=%08x\n", sr);
	return (sr & 0x1u) ? -1 : 0;
}

int main(void)
{
	const struct device *dev = DEVICE_DT_GET(WP3D_NODE);
	uint32_t id, ver, nz, i, edges, f, yaw;
	int ret;

	printk("*** mipi M14: WP3D brain contours ***\n");

	if (!device_is_ready(dev)) {
		printk("FAIL: wp3d not ready\n");
		return 1;
	}
	id = wp3d_ip_read_id(dev);
	ver = wp3d_ip_read_ver(dev);
	printk("WP3D ID=%08x VER=%08x canvas=%ux%u batch=%u\n", id, ver, WP_W,
	       WP_H, BATCH);
	if (id != WP3D_ID_VALUE) {
		printk("FAIL: bad WP3D ID\n");
		return 1;
	}

	panel_fill(0x05, 0x08, 0x0c);
	sys_cache_data_flush_range(s_panel, sizeof(s_panel));
	if (vdma_start() != 0) {
		printk("FAIL: VDMA halted\n");
		return 1;
	}

	yaw = 6;
	ret = render_frame(dev, yaw, &edges);
	if (ret != 0) {
		printk("FAIL: wp3d ret=%d\n", ret);
		return 1;
	}

	nz = 0;
	sys_cache_data_invd_range(s_wp, sizeof(s_wp));
	for (i = 0; i < WP_W * WP_H; i++) {
		if (s_wp[i] & 0x00ffffffu) {
			nz++;
		}
	}
	printk("mipi M14: edges=%u nz=%u\n", edges, nz);
	if (nz < 400u || edges < 80u) {
		printk("FAIL: sparse brain nz=%u edges=%u\n", nz, edges);
		return 1;
	}

	blit_wp();
	printk("PASS: mipi M14 brain on panel\n");

	f = 0;
	while (1) {
		yaw = (6u + f / 4u) & 63u;
		(void)render_frame(dev, yaw, &edges);
		blit_wp();
		f++;
		k_msleep(20);
	}
	return 0;
}
