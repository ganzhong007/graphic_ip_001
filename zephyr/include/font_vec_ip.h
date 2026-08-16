/* SPDX-License-Identifier: Apache-2.0 */
#ifndef FONT_VEC_IP_H
#define FONT_VEC_IP_H

#include <stdint.h>
#include <zephyr/device.h>
#include <zephyr/kernel.h>

#ifdef __cplusplus
extern "C" {
#endif

struct font_vec_job {
	uint64_t outline_pa;
	uint32_t outline_bytes;
	uint32_t seg_count;
	uint64_t dst_pa;
	uint32_t dst_stride;
	uint32_t dst_cf;
	uint32_t dst_w;
	uint32_t dst_h;
	int32_t origin_x;
	int32_t origin_y;
	int32_t bbox_x0;
	int32_t bbox_y0;
	int32_t bbox_x1;
	int32_t bbox_y1;
	uint32_t color;
	uint32_t opa;
	uint32_t aa_mode;
	uint32_t fill_rule;
	uint32_t flat_tol;
	uint32_t flags;
};

int font_vec_ip_run(const struct device *dev, const struct font_vec_job *job,
		    k_timeout_t timeout);

/** START with IRQ_EN; wait on ISR semaphore (falls back not implemented). */
int font_vec_ip_run_irq(const struct device *dev, const struct font_vec_job *job,
			k_timeout_t timeout);

uint32_t font_vec_ip_read_id(const struct device *dev);
uint32_t font_vec_ip_read_ver(const struct device *dev);
uint32_t font_vec_ip_read_status(const struct device *dev);
uint32_t font_vec_ip_perf_cycles(const struct device *dev);

#ifdef __cplusplus
}
#endif

#endif /* FONT_VEC_IP_H */
