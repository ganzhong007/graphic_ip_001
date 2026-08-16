/* SPDX-License-Identifier: Apache-2.0 */
#ifndef FONT_VEC_DRAW_H
#define FONT_VEC_DRAW_H

#include <stddef.h>
#include <stdint.h>

#include <zephyr/device.h>

#include <font_vec_ip.h>
#include <font_vec_seg.h>

#ifdef __cplusplus
extern "C" {
#endif

/** Untouched A8 sentinel used by probes (matches IP dst init). */
#define FONT_VEC_A8_UNINIT 0xA5u

/**
 * Raster outline into an A8 draw_buf via Font Vector IP (IRQ path).
 * Flushes outline + dst, runs IP, invalidates dst.
 */
int font_vec_draw_a8(const struct device *dev, const font_vec_seg_t *segs,
		     uint32_t seg_count, uint8_t *dst_a8, uint32_t w,
		     uint32_t h, uint32_t stride, uint32_t aa_mode,
		     uint32_t opa, uint32_t flat_tol, k_timeout_t timeout);

/**
 * Soft-blend A8 mask onto RGB565 canvas (LVGL-style CPU path for P2).
 * Pixels with alpha 0 or FONT_VEC_A8_UNINIT are skipped.
 * @param color_rgb565  packed RGB565 foreground
 */
void font_vec_blend_a8_rgb565(uint16_t *dst_rgb, uint32_t dst_stride_px,
			      uint32_t dst_w, uint32_t dst_h,
			      const uint8_t *mask_a8, uint32_t mask_stride,
			      uint32_t mask_w, uint32_t mask_h, int32_t ox,
			      int32_t oy, uint16_t color_rgb565);

#ifdef __cplusplus
}
#endif

#endif /* FONT_VEC_DRAW_H */
