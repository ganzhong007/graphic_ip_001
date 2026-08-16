/*
 * Font Vector IP Zephyr driver.
 * AArch64: DEVICE_MMIO_MAP required (MMU on).
 *
 * PL irq is sticky level-high until CTRL.IRQ_CLR. Configure the GIC
 * line as EDGE so a stuck-high wire cannot retrigger after EOI; still
 * clear the peripheral in the ISR (correct for level HW).
 */

#define DT_DRV_COMPAT vg_font_vec_ip

#include <zephyr/kernel.h>
#include <zephyr/device.h>
#include <zephyr/sys/sys_io.h>
#include <zephyr/sys/device_mmio.h>
#include <zephyr/sys/printk.h>
#include <zephyr/irq.h>
#include <errno.h>

#include <font_vec_ip.h>
#include <font_vec_regs.h>

struct font_vec_config {
	DEVICE_MMIO_ROM; /* must be first */
	void (*irq_config)(const struct device *dev);
	unsigned int irq_num;
};

struct font_vec_data {
	DEVICE_MMIO_RAM; /* must be first */
	struct k_sem done;
	uint32_t last_status;
	volatile uint32_t irq_count;
};

static inline mm_reg_t fv_base(const struct device *dev)
{
	return DEVICE_MMIO_GET(dev);
}

static inline uint32_t fv_read(const struct device *dev, uint32_t off)
{
	return sys_read32(fv_base(dev) + off);
}

static inline void fv_write(const struct device *dev, uint32_t off, uint32_t val)
{
	sys_write32(val, fv_base(dev) + off);
}

static void font_vec_isr(const struct device *dev)
{
	const struct font_vec_config *cfg = dev->config;
	struct font_vec_data *data = dev->data;

	irq_disable(cfg->irq_num);
	data->irq_count++;
	data->last_status = fv_read(dev, FONT_VEC_REG_STATUS);
	fv_write(dev, FONT_VEC_REG_CTRL, FONT_VEC_CTRL_IRQ_CLR);
	(void)fv_read(dev, FONT_VEC_REG_STATUS);
	k_sem_give(&data->done);
}

uint32_t font_vec_ip_read_id(const struct device *dev)
{
	return fv_read(dev, FONT_VEC_REG_ID);
}

uint32_t font_vec_ip_read_ver(const struct device *dev)
{
	return fv_read(dev, FONT_VEC_REG_VER);
}

uint32_t font_vec_ip_read_status(const struct device *dev)
{
	return fv_read(dev, FONT_VEC_REG_STATUS);
}

uint32_t font_vec_ip_perf_cycles(const struct device *dev)
{
	return fv_read(dev, FONT_VEC_REG_PERF_CYCLES);
}

static int font_vec_wait_done_poll(const struct device *dev, uint32_t *st_out)
{
	uint32_t st = 0;
	int i;

	for (i = 0; i < 100000; i++) {
		st = fv_read(dev, FONT_VEC_REG_STATUS);
		if (st & (FONT_VEC_STATUS_DONE | FONT_VEC_STATUS_ERR)) {
			if (st_out) {
				*st_out = st;
			}
			return (st & FONT_VEC_STATUS_ERR) ? -EIO : 0;
		}
	}
	if (st_out) {
		*st_out = st;
	}
	return -ETIMEDOUT;
}

static void font_vec_load_job(const struct device *dev, const struct font_vec_job *job)
{
	fv_write(dev, FONT_VEC_REG_OUTLINE_LO, (uint32_t)(job->outline_pa & 0xffffffffu));
	fv_write(dev, FONT_VEC_REG_OUTLINE_HI, (uint32_t)(job->outline_pa >> 32));
	fv_write(dev, FONT_VEC_REG_OUTLINE_BYTES, job->outline_bytes);
	fv_write(dev, FONT_VEC_REG_SEG_COUNT, job->seg_count);
	fv_write(dev, FONT_VEC_REG_DST_LO, (uint32_t)(job->dst_pa & 0xffffffffu));
	fv_write(dev, FONT_VEC_REG_DST_HI, (uint32_t)(job->dst_pa >> 32));
	fv_write(dev, FONT_VEC_REG_DST_STRIDE, job->dst_stride);
	fv_write(dev, FONT_VEC_REG_DST_CF, job->dst_cf);
	fv_write(dev, FONT_VEC_REG_DST_W, job->dst_w);
	fv_write(dev, FONT_VEC_REG_DST_H, job->dst_h);
	fv_write(dev, FONT_VEC_REG_ORIGIN_X, (uint32_t)job->origin_x);
	fv_write(dev, FONT_VEC_REG_ORIGIN_Y, (uint32_t)job->origin_y);
	fv_write(dev, FONT_VEC_REG_BBOX_X0, (uint32_t)job->bbox_x0);
	fv_write(dev, FONT_VEC_REG_BBOX_Y0, (uint32_t)job->bbox_y0);
	fv_write(dev, FONT_VEC_REG_BBOX_X1, (uint32_t)job->bbox_x1);
	fv_write(dev, FONT_VEC_REG_BBOX_Y1, (uint32_t)job->bbox_y1);
	fv_write(dev, FONT_VEC_REG_COLOR, job->color);
	fv_write(dev, FONT_VEC_REG_OPA, job->opa);
	fv_write(dev, FONT_VEC_REG_AA_MODE, job->aa_mode);
	fv_write(dev, FONT_VEC_REG_FILL_RULE, job->fill_rule);
	fv_write(dev, FONT_VEC_REG_FLAT_TOL, job->flat_tol);
	fv_write(dev, FONT_VEC_REG_FLAGS, job->flags);
}

int font_vec_ip_run(const struct device *dev, const struct font_vec_job *job,
		    k_timeout_t timeout)
{
	struct font_vec_data *data = dev->data;
	uint32_t st;
	int ret;

	ARG_UNUSED(timeout);

	if (!device_is_ready(dev) || job == NULL) {
		return -EINVAL;
	}

	st = fv_read(dev, FONT_VEC_REG_STATUS);
	if (st & FONT_VEC_STATUS_BUSY) {
		return -EBUSY;
	}

	font_vec_load_job(dev, job);

	fv_write(dev, FONT_VEC_REG_CTRL, FONT_VEC_CTRL_START);
	ret = font_vec_wait_done_poll(dev, &st);
	data->last_status = st;
	if (ret != 0) {
		fv_write(dev, FONT_VEC_REG_CTRL, FONT_VEC_CTRL_ABORT);
		return -ETIMEDOUT;
	}
	return 0;
}

int font_vec_ip_run_irq(const struct device *dev, const struct font_vec_job *job,
			k_timeout_t timeout)
{
	const struct font_vec_config *cfg = dev->config;
	struct font_vec_data *data = dev->data;
	uint32_t st;
	int ret;

	ARG_UNUSED(timeout);

	if (!device_is_ready(dev) || job == NULL) {
		return -EINVAL;
	}

	st = fv_read(dev, FONT_VEC_REG_STATUS);
	if (st & FONT_VEC_STATUS_BUSY) {
		return -EBUSY;
	}

	font_vec_load_job(dev, job);
	k_sem_reset(&data->done);
	data->irq_count = 0;

	printk("font_vec: IRQ_CLR\n");
	fv_write(dev, FONT_VEC_REG_CTRL, FONT_VEC_CTRL_IRQ_CLR);
	printk("font_vec: irq_enable(%u)\n", cfg->irq_num);
	irq_enable(cfg->irq_num);
	printk("font_vec: START|IRQ_EN\n");
	fv_write(dev, FONT_VEC_REG_CTRL,
		 FONT_VEC_CTRL_IRQ_EN | FONT_VEC_CTRL_START);

	ret = k_sem_take(&data->done, timeout);
	if (ret != 0) {
		/* Busy-wait fallback if system tick is still dead. */
		for (int i = 0; i < 2000000 && data->irq_count == 0; i++) {
		}
		ret = (data->irq_count != 0) ? 0 : -ETIMEDOUT;
	}

	fv_write(dev, FONT_VEC_REG_CTRL, FONT_VEC_CTRL_IRQ_CLR);
	st = fv_read(dev, FONT_VEC_REG_STATUS);
	data->last_status = st;
	irq_disable(cfg->irq_num);

	if (ret != 0) {
		if (font_vec_wait_done_poll(dev, &st) == 0) {
			data->last_status = st;
			printk("font_vec: IRQ missed (irq_count=%u), poll DONE\n",
			       data->irq_count);
			return -EAGAIN;
		}
		printk("font_vec: IRQ timeout irq_count=%u STATUS=%08x\n",
		       data->irq_count, st);
		return -ETIMEDOUT;
	}

	if (!(st & FONT_VEC_STATUS_DONE) || (st & FONT_VEC_STATUS_ERR)) {
		return -EIO;
	}
	printk("font_vec: IRQ ok irq_count=%u STATUS=%08x\n", data->irq_count,
	       st);
	return 0;
}

static int font_vec_init(const struct device *dev)
{
	const struct font_vec_config *cfg = dev->config;
	struct font_vec_data *data = dev->data;
	uint32_t id;

	DEVICE_MMIO_MAP(dev, K_MEM_CACHE_NONE);

	k_sem_init(&data->done, 0, 1);
	data->irq_count = 0;

	id = fv_read(dev, FONT_VEC_REG_ID);
	if (id != FONT_VEC_ID_VALUE) {
		return -ENODEV;
	}

	if (cfg->irq_config) {
		cfg->irq_config(dev);
	}

	fv_write(dev, FONT_VEC_REG_CTRL, FONT_VEC_CTRL_IRQ_CLR);
	return 0;
}

#define FONT_VEC_IRQ_CONFIG(n)                                                 \
	static void font_vec_irq_config_##n(const struct device *dev)          \
	{                                                                      \
		ARG_UNUSED(dev);                                               \
		IRQ_CONNECT(DT_INST_IRQN(n), DT_INST_IRQ(n, priority),         \
			    font_vec_isr, DEVICE_DT_INST_GET(n),               \
			    DT_INST_IRQ(n, flags));                            \
	}

#define FONT_VEC_DEFINE(n)                                                     \
	FONT_VEC_IRQ_CONFIG(n)                                                 \
	static struct font_vec_data font_vec_data_##n;                         \
	static const struct font_vec_config font_vec_config_##n = {            \
		DEVICE_MMIO_ROM_INIT(DT_DRV_INST(n)),                          \
		.irq_config = font_vec_irq_config_##n,                         \
		.irq_num = DT_INST_IRQN(n),                                    \
	};                                                                     \
	DEVICE_DT_INST_DEFINE(n, font_vec_init, NULL, &font_vec_data_##n,      \
			      &font_vec_config_##n, POST_KERNEL,               \
			      CONFIG_KERNEL_INIT_PRIORITY_DEVICE, NULL);

DT_INST_FOREACH_STATUS_OKAY(FONT_VEC_DEFINE)
