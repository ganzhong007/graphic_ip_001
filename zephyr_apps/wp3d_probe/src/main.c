#include <zephyr/kernel.h>
#include <zephyr/device.h>
#include <zephyr/sys/printk.h>
#include <zephyr/cache.h>
#include <string.h>

#include <wp3d_render_ip.h>
#include <wp3d_regs.h>
#include <wp3d_types.h>

#define WP3D_NODE DT_NODELABEL(wp3d)
#define FB_W 64u
#define FB_H 64u
#define D0C_FRAMES 120u
#define D0C_HZ 120u

static uint32_t s_fb[FB_W * FB_H] __aligned(64);
static wp3d_vertex_t s_vtx[8] __aligned(64);
static wp3d_edge_t s_edge[8] __aligned(64);
static wp3d_particle_t s_prt[4] __aligned(64);

static uint64_t ptr_to_pa(const void *p)
{
	return (uint64_t)k_mem_phys_addr(p);
}

static void fill_scene_d0(void)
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
				      .life = 255, .size_seed = 1 };
	s_prt[1] = (wp3d_particle_t){ .x = 16 << 8, .y = 48 << 8, .z = 200 << 8,
				      .life = 200, .size_seed = 1 };
}

static void fill_scene_d1(void)
{
	fill_scene_d0();
	/* Fully off-screen edge → frustum drop */
	s_vtx[4] = (wp3d_vertex_t){ .x = 200 << 8, .y = 200 << 8, .z = 0, .pad = 0 };
	s_vtx[5] = (wp3d_vertex_t){ .x = 210 << 8, .y = 210 << 8, .z = 10 << 8, .pad = 0 };
	s_edge[4] = WP3D_EDGE_PACK(4, 5);
	/* Larger sprites (size_seed low nibble = size) */
	s_prt[0].size_seed = 3;
	s_prt[1].size_seed = 4;
	s_prt[2] = (wp3d_particle_t){ .x = 40 << 8, .y = 20 << 8, .z = 90 << 8,
				      .life = 255, .size_seed = 2 };
}

static void flush_bufs(void)
{
	sys_cache_data_flush_range(s_vtx, sizeof(s_vtx));
	sys_cache_data_flush_range(s_edge, sizeof(s_edge));
	sys_cache_data_flush_range(s_prt, sizeof(s_prt));
	sys_cache_data_flush_range(s_fb, sizeof(s_fb));
}

static void make_job(struct wp3d_job *job, uint32_t vtx_n, uint32_t edge_n,
		     uint32_t prt_n)
{
	memset(job, 0, sizeof(*job));
	job->dst_pa = ptr_to_pa(s_fb);
	job->dst_stride = FB_W * 4u;
	job->dst_cf = WP3D_CF_ARGB8888;
	job->dst_w = FB_W;
	job->dst_h = FB_H;
	job->disp_mode = WP3D_MODE_COLOR_24BIT;
	job->vtx_pa = ptr_to_pa(s_vtx);
	job->vtx_count = vtx_n;
	job->edge_pa = ptr_to_pa(s_edge);
	job->edge_count = edge_n;
	job->wire_quota = edge_n;
	job->prt_pa = ptr_to_pa(s_prt);
	job->prt_capacity = prt_n;
	job->prt_quota = prt_n;
}

static uint32_t count_nonzero(void)
{
	uint32_t i, n = 0;

	sys_cache_data_invd_range(s_fb, sizeof(s_fb));
	for (i = 0; i < FB_W * FB_H; i++) {
		if (s_fb[i] & 0x00ffffffu) {
			n++;
		}
	}
	return n;
}

int main(void)
{
	const struct device *dev = DEVICE_DT_GET(WP3D_NODE);
	struct wp3d_job job;
	uint32_t id, ver, st, wf, pt, pix, drop, nonzero;
	uint32_t overruns = 0, max_perf = 0;
	int64_t t0, t1;
	int ret;

	printk("*** wp3d probe (D4a token+atw) ***\n");
	k_msleep(50);

	if (!device_is_ready(dev)) {
		printk("FAIL: wp3d not ready\n");
		return 0;
	}

	id = wp3d_ip_read_id(dev);
	ver = wp3d_ip_read_ver(dev);
	printk("ID=%08x VER=%08x\n", id, ver);
	if (id != WP3D_ID_VALUE || ver != WP3D_VER_D4A) {
		printk("FAIL: bad ID/VER (need %08x)\n", WP3D_VER_D4A);
		return 0;
	}

	/* ---- D0b ---- */
	fill_scene_d0();
	memset(s_fb, 0, sizeof(s_fb));
	flush_bufs();
	make_job(&job, 4, 4, 4);
	ret = wp3d_ip_run_poll(dev, &job, K_MSEC(5000));
	st = wp3d_ip_read_status(dev);
	nonzero = count_nonzero();
	wf = wp3d_ip_read_stat(dev, WP3D_REG_STAT_WF_DONE);
	pt = wp3d_ip_read_stat(dev, WP3D_REG_STAT_PT_DONE);
	pix = wp3d_ip_read_stat(dev, WP3D_REG_STAT_PIX_WRITES);
	printk("D0b ret=%d st=%08x wf=%u pt=%u pix=%u nz=%u\n", ret, st, wf, pt,
	       pix, nonzero);
	if (!(ret == 0 && (st & WP3D_STATUS_DONE) && nonzero > 10u)) {
		printk("FAIL: wp3d D0b\n");
		return 0;
	}
	printk("PASS: wp3d dual wire+particle D0b\n");

	/* ---- D0c (60 frames) ---- */
	memset(s_fb, 0, sizeof(s_fb));
	flush_bufs();
	t0 = k_uptime_get();
	ret = wp3d_ip_run_hz(dev, &job, 60u, D0C_HZ, &overruns, &max_perf);
	t1 = k_uptime_get();
	st = wp3d_ip_read_status(dev);
	printk("D0c frames=60 ov=%u max_perf=%u elapsed_ms=%lld st=%08x\n",
	       overruns, max_perf, (long long)(t1 - t0), st);
	if (ret < 0 || overruns != 0u || (t1 - t0) < 400 || (t1 - t0) > 800) {
		printk("FAIL: wp3d D0c\n");
		return 0;
	}
	printk("PASS: wp3d D0c 120Hz no overrun\n");

	/* ---- D1a ---- */
	fill_scene_d1();
	memset(s_fb, 0, sizeof(s_fb));
	flush_bufs();
	make_job(&job, 6, 5, 4);
	ret = wp3d_ip_run_poll(dev, &job, K_MSEC(5000));
	st = wp3d_ip_read_status(dev);
	nonzero = count_nonzero();
	drop = wp3d_ip_read_stat(dev, WP3D_REG_STAT_WF_DROP);
	pix = wp3d_ip_read_stat(dev, WP3D_REG_STAT_PIX_WRITES);
	printk("D1a ret=%d drop=%u pix=%u nz=%u\n", ret, drop, pix, nonzero);
	if (!(ret == 0 && drop >= 1u && pix >= 200u && nonzero > 50u)) {
		printk("FAIL: wp3d D1\n");
		return 0;
	}
	printk("PASS: wp3d D1 frustum+size\n");

	/* ---- D2a ---- */
	fill_scene_d0();
	s_vtx[0].z = 200 << 8;
	s_vtx[1].z = 210 << 8;
	s_prt[1].z = 220 << 8;
	s_prt[1].life = 255;
	memset(s_fb, 0, sizeof(s_fb));
	flush_bufs();
	make_job(&job, 4, 4, 4);
	job.depth_fog = 100u;
	job.flags = WP3D_FLAG_HOLLOW_Z_EN | WP3D_FLAG_POINT_Z_EN;
	ret = wp3d_ip_run_poll(dev, &job, K_MSEC(5000));
	st = wp3d_ip_read_status(dev);
	drop = wp3d_ip_read_stat(dev, WP3D_REG_STAT_WF_DROP);
	{
		uint32_t pdrop = wp3d_ip_read_stat(dev, WP3D_REG_STAT_PT_DROP);

		printk("D2a ret=%d wf_drop=%u pt_drop=%u\n", ret, drop, pdrop);
		if (!(ret == 0 && drop >= 1u && pdrop >= 1u)) {
			printk("FAIL: wp3d D2 hollowz\n");
			return 0;
		}
	}
	printk("PASS: wp3d D2 hollowz\n");

	/* ---- D2b: Glow-AA + STEP_P ---- */
	fill_scene_d0();
	/* life=1 + STEP → dies before plot (pt_drop); glow expands wire pixels */
	s_prt[0].life = 1;
	s_prt[0].size_seed = (uint8_t)((9u << 4) | 1u); /* vel=+1 */
	s_prt[1].life = 0;
	memset(s_fb, 0, sizeof(s_fb));
	flush_bufs();
	make_job(&job, 4, 4, 4);
	job.glow_radius = 1u;
	job.step_dt = 1u;
	job.flags = WP3D_FLAG_STEP_P_EN;
	ret = wp3d_ip_run_poll(dev, &job, K_MSEC(5000));
	st = wp3d_ip_read_status(dev);
	pix = wp3d_ip_read_stat(dev, WP3D_REG_STAT_PIX_WRITES);
	nonzero = count_nonzero();
	{
		uint32_t pdrop = wp3d_ip_read_stat(dev, WP3D_REG_STAT_PT_DROP);

		printk("D2b ret=%d pix=%u nz=%u pt_drop=%u\n", ret, pix, nonzero,
		       pdrop);
		if (!(ret == 0 && (st & WP3D_STATUS_DONE) && pix >= 400u &&
		      pdrop >= 1u)) {
			printk("FAIL: wp3d D2b pix=%u pt_drop=%u\n", pix, pdrop);
			return 0;
		}
	}
	printk("PASS: wp3d D2b glow+step\n");

	/* ---- D3a: dirty edge + undirected dedup + particle slab ---- */
	fill_scene_d0();
	s_edge[4] = WP3D_EDGE_PACK(0, 1); /* duplicate of edge 0 */
	s_prt[0].life = 255;
	s_prt[1].life = 255;
	s_prt[1].z = 0;
	memset(s_fb, 0, sizeof(s_fb));
	flush_bufs();
	make_job(&job, 4, 5, 4);
	job.edge_dirty = 0x17u; /* bits 0,1,2,4 — skip edge 3 (dirty miss) */
	job.slab_mask0 = 0x1u;  /* only particle 0 */
	ret = wp3d_ip_run_poll(dev, &job, K_MSEC(5000));
	st = wp3d_ip_read_status(dev);
	drop = wp3d_ip_read_stat(dev, WP3D_REG_STAT_WF_DROP);
	{
		uint32_t pdrop = wp3d_ip_read_stat(dev, WP3D_REG_STAT_PT_DROP);

		printk("D3a ret=%d wf_drop=%u pt_drop=%u st=%08x\n", ret, drop,
		       pdrop, st);
		/* dirty skip edge3 + dedup edge4 → wf_drop>=2; slab skips prt1 */
		if (ret == 0 && (st & WP3D_STATUS_DONE) && drop >= 2u &&
		    pdrop >= 1u) {
			printk("PASS: wp3d D3 dirty+dedup+slab\n");
		} else {
			printk("FAIL: wp3d D3 wf_drop=%u pt_drop=%u\n", drop,
			       pdrop);
			return 0;
		}
	}

	/* ---- D4a: token Ww:Wp + ATW pixel shift ---- */
	fill_scene_d0();
	memset(s_fb, 0, sizeof(s_fb));
	flush_bufs();
	make_job(&job, 4, 4, 4);
	job.token_weight = (1u << 16) | 3u; /* Ww=3 Wp=1 */
	job.atw_yaw = 10;
	job.atw_pitch = 0;
	job.atw_max_px = 32;
	job.ctrl_extra = WP3D_CTRL_EN_ATW;
	ret = wp3d_ip_run_poll(dev, &job, K_MSEC(5000));
	st = wp3d_ip_read_status(dev);
	sys_cache_data_invd_range(s_fb, sizeof(s_fb));
	{
		uint32_t tw = wp3d_ip_read_stat(dev, WP3D_REG_STAT_TOKENS_W);
		uint32_t tp = wp3d_ip_read_stat(dev, WP3D_REG_STAT_TOKENS_P);
		uint32_t fl = wp3d_ip_read_stat(dev, WP3D_REG_STAT_FLAGS);
		/* Top edge y=8 shifted +10 → sample (18,8) */
		uint32_t sample = s_fb[8u * FB_W + 18u] & 0x00ffffffu;

		printk("D4a ret=%d tok_w=%u tok_p=%u flags=%08x sample18=%08x\n",
		       ret, tw, tp, fl, sample);
		if (ret == 0 && (st & WP3D_STATUS_DONE) && tw >= 1u && tp >= 1u &&
		    (fl & WP3D_STAT_FLAG_ATW) && sample != 0u) {
			printk("PASS: wp3d D4 token+atw\n");
		} else {
			printk("FAIL: wp3d D4 tw=%u tp=%u fl=%08x s=%08x\n", tw,
			       tp, fl, sample);
		}
	}
	return 0;
}
