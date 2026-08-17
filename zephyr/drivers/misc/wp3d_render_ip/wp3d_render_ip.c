/*
 * WP3D Render IP Zephyr driver (AuraCore D0c).
 */
#define DT_DRV_COMPAT vg_wp3d_render_ip

#include <zephyr/kernel.h>
#include <zephyr/device.h>
#include <zephyr/sys/sys_io.h>
#include <zephyr/sys/device_mmio.h>
#include <zephyr/sys/printk.h>
#include <zephyr/irq.h>
#include <errno.h>
#include <stdint.h>

#include <wp3d_render_ip.h>
#include <wp3d_regs.h>

struct wp3d_config {
	DEVICE_MMIO_ROM;
	void (*irq_config)(const struct device *dev);
	unsigned int irq_num;
};

struct wp3d_data {
	DEVICE_MMIO_RAM;
	struct k_sem done;
	volatile uint32_t irq_count;
};

static inline mm_reg_t wp_base(const struct device *dev)
{
	return DEVICE_MMIO_GET(dev);
}

static inline uint32_t wp_read(const struct device *dev, uint32_t off)
{
	return sys_read32(wp_base(dev) + off);
}

static inline void wp_write(const struct device *dev, uint32_t off, uint32_t val)
{
	sys_write32(val, wp_base(dev) + off);
}

static void wp3d_isr(const struct device *dev)
{
	const struct wp3d_config *cfg = dev->config;
	struct wp3d_data *data = dev->data;

	irq_disable(cfg->irq_num);
	data->irq_count++;
	wp_write(dev, WP3D_REG_CTRL, WP3D_CTRL_IRQ_CLR);
	k_sem_give(&data->done);
}

uint32_t wp3d_ip_read_id(const struct device *dev)
{
	return wp_read(dev, WP3D_REG_ID);
}

uint32_t wp3d_ip_read_ver(const struct device *dev)
{
	return wp_read(dev, WP3D_REG_VER);
}

uint32_t wp3d_ip_read_status(const struct device *dev)
{
	return wp_read(dev, WP3D_REG_STATUS);
}

uint32_t wp3d_ip_read_stat(const struct device *dev, uint32_t off)
{
	return wp_read(dev, off);
}

uint32_t wp3d_ip_read_perf(const struct device *dev)
{
	return wp_read(dev, WP3D_REG_PERF_CYCLES);
}

void wp3d_ip_load_job(const struct device *dev, const struct wp3d_job *job)
{
	wp_write(dev, WP3D_REG_DST_LO, (uint32_t)(job->dst_pa & 0xffffffffu));
	wp_write(dev, WP3D_REG_DST_HI, (uint32_t)(job->dst_pa >> 32));
	wp_write(dev, WP3D_REG_DST_STRIDE, job->dst_stride);
	wp_write(dev, WP3D_REG_DST_CF, job->dst_cf);
	wp_write(dev, WP3D_REG_DST_W, job->dst_w);
	wp_write(dev, WP3D_REG_DST_H, job->dst_h);
	wp_write(dev, WP3D_REG_ORIGIN_X, (uint32_t)job->origin_x);
	wp_write(dev, WP3D_REG_ORIGIN_Y, (uint32_t)job->origin_y);
	wp_write(dev, WP3D_REG_DISP_MODE, job->disp_mode);
	wp_write(dev, WP3D_REG_DEPTH_FOG, job->depth_fog);
	wp_write(dev, WP3D_REG_FLAGS, job->flags);
	wp_write(dev, WP3D_REG_GLOW_RADIUS, job->glow_radius);
	wp_write(dev, WP3D_REG_STEP_DT, job->step_dt);
	wp_write(dev, WP3D_REG_FRAME_HZ, 120u);
	wp_write(dev, WP3D_REG_TOKEN_WEIGHT,
		 job->token_weight ? job->token_weight : ((1u << 16) | 1u));
	wp_write(dev, WP3D_REG_ATW_YAW, (uint32_t)(int32_t)job->atw_yaw);
	wp_write(dev, WP3D_REG_ATW_PITCH, (uint32_t)(int32_t)job->atw_pitch);
	wp_write(dev, WP3D_REG_ATW_MAX_PX,
		 job->atw_max_px ? job->atw_max_px : 32u);
	wp_write(dev, WP3D_REG_VTX_LO, (uint32_t)(job->vtx_pa & 0xffffffffu));
	wp_write(dev, WP3D_REG_VTX_HI, (uint32_t)(job->vtx_pa >> 32));
	wp_write(dev, WP3D_REG_VTX_COUNT, job->vtx_count);
	wp_write(dev, WP3D_REG_EDGE_LO, (uint32_t)(job->edge_pa & 0xffffffffu));
	wp_write(dev, WP3D_REG_EDGE_HI, (uint32_t)(job->edge_pa >> 32));
	wp_write(dev, WP3D_REG_EDGE_COUNT, job->edge_count);
	wp_write(dev, WP3D_REG_WIRE_QUOTA,
		 job->wire_quota ? job->wire_quota : job->edge_count);
	wp_write(dev, WP3D_REG_EDGE_DIRTY, job->edge_dirty);
	wp_write(dev, WP3D_REG_PRT_LO, (uint32_t)(job->prt_pa & 0xffffffffu));
	wp_write(dev, WP3D_REG_PRT_HI, (uint32_t)(job->prt_pa >> 32));
	wp_write(dev, WP3D_REG_PRT_CAPACITY, job->prt_capacity);
	wp_write(dev, WP3D_REG_PRT_QUOTA,
		 job->prt_quota ? job->prt_quota : job->prt_capacity);
	wp_write(dev, WP3D_REG_PRT_SLAB_MASK0, job->slab_mask0);
}

int wp3d_ip_start(const struct device *dev, uint32_t ctrl_extra)
{
	uint32_t st = wp_read(dev, WP3D_REG_STATUS);
	uint32_t ctrl = WP3D_CTRL_START | WP3D_CTRL_EN_WIRE |
			WP3D_CTRL_EN_PARTICLE | ctrl_extra;

	if (st & WP3D_STATUS_BUSY) {
		/* Still write START so HW latches OVERRUN sticky bits. */
		wp_write(dev, WP3D_REG_CTRL, ctrl);
		return -EBUSY;
	}
	wp_write(dev, WP3D_REG_CTRL, ctrl);
	return 0;
}

int wp3d_ip_wait_done(const struct device *dev, k_timeout_t timeout)
{
	uint32_t st;
	int64_t t0 = k_uptime_get();
	int64_t lim_ms = K_TIMEOUT_EQ(timeout, K_FOREVER)
				 ? INT64_MAX
				 : (int64_t)k_ticks_to_ms_floor64(timeout.ticks);

	while (1) {
		st = wp_read(dev, WP3D_REG_STATUS);
		if (st & WP3D_STATUS_ERR) {
			return -EIO;
		}
		if (st & WP3D_STATUS_DONE) {
			return 0;
		}
		if ((k_uptime_get() - t0) > lim_ms) {
			return -ETIMEDOUT;
		}
		k_busy_wait(5);
	}
}

int wp3d_ip_run_poll(const struct device *dev, const struct wp3d_job *job,
		     k_timeout_t timeout)
{
	int ret;

	if (job == NULL) {
		return -EINVAL;
	}
	wp3d_ip_load_job(dev, job);
	ret = wp3d_ip_start(dev, job->ctrl_extra);
	if (ret) {
		return ret;
	}
	return wp3d_ip_wait_done(dev, timeout);
}

int wp3d_ip_run_hz(const struct device *dev, const struct wp3d_job *job,
		   uint32_t frames, uint32_t hz, uint32_t *out_overruns,
		   uint32_t *out_max_perf)
{
	uint32_t i;
	uint32_t overruns = 0;
	uint32_t max_perf = 0;
	uint32_t period_us;
	int64_t t_start_us;
	int ret;

	if (job == NULL || frames == 0u || hz == 0u) {
		return -EINVAL;
	}
	period_us = 1000000u / hz;
	wp3d_ip_load_job(dev, job);
	wp_write(dev, WP3D_REG_FRAME_HZ, hz);

	t_start_us = (int64_t)k_uptime_get() * 1000;

	for (i = 0; i < frames; i++) {
		int64_t deadline_us = t_start_us + (int64_t)(i + 1u) * period_us;
		uint32_t st;
		uint32_t perf;

		ret = wp3d_ip_start(dev, job->ctrl_extra);
		if (ret == -EBUSY) {
			overruns++;
			/* Wait current frame so we can resync. */
			(void)wp3d_ip_wait_done(dev, K_MSEC(20));
			ret = wp3d_ip_start(dev, job->ctrl_extra);
		}
		if (ret) {
			if (out_overruns) {
				*out_overruns = overruns;
			}
			return ret;
		}
		ret = wp3d_ip_wait_done(dev, K_MSEC(20));
		if (ret) {
			if (out_overruns) {
				*out_overruns = overruns;
			}
			return ret;
		}
		perf = wp3d_ip_read_perf(dev);
		if (perf > max_perf) {
			max_perf = perf;
		}
		st = wp3d_ip_read_status(dev);
		if (st & (WP3D_STATUS_OVERRUN_W | WP3D_STATUS_OVERRUN_P)) {
			overruns++;
		}

		/* Pace to next 1/hz boundary (busy-wait for tight 120 Hz). */
		while (1) {
			int64_t now_us = (int64_t)k_uptime_get() * 1000;
			int64_t rem = deadline_us - now_us;

			if (rem <= 0) {
				break;
			}
			if (rem > 200) {
				k_busy_wait(100);
			} else {
				k_busy_wait((uint32_t)rem);
				break;
			}
		}
	}

	if (out_overruns) {
		*out_overruns = overruns;
	}
	if (out_max_perf) {
		*out_max_perf = max_perf;
	}
	return (int)overruns;
}

static int wp3d_init(const struct device *dev)
{
	const struct wp3d_config *cfg = dev->config;
	struct wp3d_data *data = dev->data;

	DEVICE_MMIO_MAP(dev, K_MEM_CACHE_NONE);
	k_sem_init(&data->done, 0, 1);
	data->irq_count = 0;
	if (cfg->irq_config) {
		cfg->irq_config(dev);
	}
	printk("wp3d: mapped id=%08x ver=%08x\n", wp3d_ip_read_id(dev),
	       wp3d_ip_read_ver(dev));
	return 0;
}

#define WP3D_INIT(n)                                                           \
	static void wp3d_irq_config_##n(const struct device *dev)              \
	{                                                                      \
		IRQ_CONNECT(DT_INST_IRQN(n), DT_INST_IRQ(n, priority),         \
			    wp3d_isr, DEVICE_DT_INST_GET(n), 0);               \
		irq_enable(DT_INST_IRQN(n));                                   \
	}                                                                      \
	static struct wp3d_data wp3d_data_##n;                                 \
	static const struct wp3d_config wp3d_cfg_##n = {                       \
		DEVICE_MMIO_ROM_INIT(DT_DRV_INST(n)),                          \
		.irq_config = wp3d_irq_config_##n,                             \
		.irq_num = DT_INST_IRQN(n),                                    \
	};                                                                     \
	DEVICE_DT_INST_DEFINE(n, wp3d_init, NULL, &wp3d_data_##n,              \
			      &wp3d_cfg_##n, POST_KERNEL,                      \
			      CONFIG_KERNEL_INIT_PRIORITY_DEVICE, NULL);

DT_INST_FOREACH_STATUS_OKAY(WP3D_INIT)
