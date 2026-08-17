/* SPDX-License-Identifier: Apache-2.0 */
#ifndef WP3D_RENDER_IP_H
#define WP3D_RENDER_IP_H

#include <stdint.h>
#include <zephyr/device.h>
#include <zephyr/kernel.h>

#ifdef __cplusplus
extern "C" {
#endif

struct wp3d_job {
	uint64_t dst_pa;
	uint32_t dst_stride;
	uint32_t dst_cf;
	uint32_t dst_w;
	uint32_t dst_h;
	int32_t origin_x;
	int32_t origin_y;
	uint32_t disp_mode;
	uint32_t depth_fog;
	uint32_t flags;
	uint32_t glow_radius;
	uint32_t step_dt;
	uint32_t ctrl_extra; /* OR into CTRL besides START/IRQ */
	uint64_t vtx_pa;
	uint32_t vtx_count;
	uint64_t edge_pa;
	uint32_t edge_count;
	uint32_t wire_quota;
	uint32_t edge_dirty; /* 0=all; else bitN enables edge N */
	uint64_t prt_pa;
	uint32_t prt_capacity;
	uint32_t prt_quota;
	uint32_t slab_mask0; /* 0=all; else bitN enables particle N */
	uint32_t token_weight; /* [15:0]=Ww [31:16]=Wp; 0→1 */
	int16_t atw_yaw;
	int16_t atw_pitch;
	uint16_t atw_max_px;
};

uint32_t wp3d_ip_read_id(const struct device *dev);
uint32_t wp3d_ip_read_ver(const struct device *dev);
uint32_t wp3d_ip_read_status(const struct device *dev);
uint32_t wp3d_ip_read_stat(const struct device *dev, uint32_t off);
uint32_t wp3d_ip_read_perf(const struct device *dev);
void wp3d_ip_load_job(const struct device *dev, const struct wp3d_job *job);
int wp3d_ip_start(const struct device *dev, uint32_t ctrl_extra);
int wp3d_ip_wait_done(const struct device *dev, k_timeout_t timeout);
int wp3d_ip_run_poll(const struct device *dev, const struct wp3d_job *job,
		     k_timeout_t timeout);
/* Fire N frames paced at hz (default 120). Returns overrun count (>=0) or -errno. */
int wp3d_ip_run_hz(const struct device *dev, const struct wp3d_job *job,
		   uint32_t frames, uint32_t hz, uint32_t *out_overruns,
		   uint32_t *out_max_perf);

#ifdef __cplusplus
}
#endif

#endif /* WP3D_RENDER_IP_H */
