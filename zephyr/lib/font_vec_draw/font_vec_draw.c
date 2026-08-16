/* SPDX-License-Identifier: Apache-2.0 */
#include <errno.h>
#include <string.h>
#include <zephyr/cache.h>
#include <zephyr/kernel.h>
#include <zephyr/sys/util.h>

#include <font_vec_draw.h>
#include <font_vec_regs.h>

static uint8_t blend_chan(uint8_t fg, uint8_t bg, uint8_t a)
{
	/* (fg*a + bg*(255-a) + 127) / 255 */
	return (uint8_t)(((uint16_t)fg * a + (uint16_t)bg * (255u - a) + 127u) /
			 255u);
}

static void rgb565_unpack(uint16_t c, uint8_t *r, uint8_t *g, uint8_t *b)
{
	*r = (uint8_t)(((c >> 11) & 0x1f) * 255 / 31);
	*g = (uint8_t)(((c >> 5) & 0x3f) * 255 / 63);
	*b = (uint8_t)((c & 0x1f) * 255 / 31);
}

static uint16_t rgb565_pack(uint8_t r, uint8_t g, uint8_t b)
{
	return (uint16_t)(((r * 31 / 255) << 11) | ((g * 63 / 255) << 5) |
			  (b * 31 / 255));
}

int font_vec_draw_a8(const struct device *dev, const font_vec_seg_t *segs,
		     uint32_t seg_count, uint8_t *dst_a8, uint32_t w,
		     uint32_t h, uint32_t stride, uint32_t aa_mode,
		     uint32_t opa, uint32_t flat_tol, k_timeout_t timeout)
{
	struct font_vec_job job = {0};
	uintptr_t dst_pa, out_pa;
	size_t dst_bytes = (size_t)stride * h;
	size_t out_bytes = (size_t)seg_count * sizeof(font_vec_seg_t);
	int ret;

	if (dev == NULL || segs == NULL || dst_a8 == NULL || seg_count == 0 ||
	    w == 0 || h == 0 || stride < w) {
		return -EINVAL;
	}

	dst_pa = k_mem_phys_addr(dst_a8);
	out_pa = k_mem_phys_addr((void *)segs);
	sys_cache_data_flush_range((void *)segs, out_bytes);
	sys_cache_data_flush_range(dst_a8, dst_bytes);

	job.outline_pa = (uint64_t)out_pa;
	job.outline_bytes = (uint32_t)out_bytes;
	job.seg_count = seg_count;
	job.dst_pa = (uint64_t)dst_pa;
	job.dst_stride = stride;
	job.dst_cf = FONT_VEC_CF_A8;
	job.dst_w = w;
	job.dst_h = h;
	job.opa = opa;
	job.aa_mode = aa_mode;
	job.fill_rule = FONT_VEC_FILL_ODD_EVEN;
	job.flat_tol = flat_tol;

	ret = font_vec_ip_run_irq(dev, &job, timeout);
	sys_cache_data_invd_range(dst_a8, dst_bytes);
	return ret;
}

void font_vec_blend_a8_rgb565(uint16_t *dst_rgb, uint32_t dst_stride_px,
			      uint32_t dst_w, uint32_t dst_h,
			      const uint8_t *mask_a8, uint32_t mask_stride,
			      uint32_t mask_w, uint32_t mask_h, int32_t ox,
			      int32_t oy, uint16_t color_rgb565)
{
	uint8_t fr, fg, fb;
	uint32_t y, x;

	if (dst_rgb == NULL || mask_a8 == NULL) {
		return;
	}

	rgb565_unpack(color_rgb565, &fr, &fg, &fb);

	for (y = 0; y < mask_h; y++) {
		int32_t dy = oy + (int32_t)y;

		if (dy < 0 || (uint32_t)dy >= dst_h) {
			continue;
		}
		for (x = 0; x < mask_w; x++) {
			int32_t dx = ox + (int32_t)x;
			uint8_t a;
			uint8_t br, bg, bb;
			uint16_t *pix;

			if (dx < 0 || (uint32_t)dx >= dst_w) {
				continue;
			}
			a = mask_a8[y * mask_stride + x];
			if (a == 0u || a == FONT_VEC_A8_UNINIT) {
				continue;
			}
			pix = &dst_rgb[(uint32_t)dy * dst_stride_px +
				       (uint32_t)dx];
			rgb565_unpack(*pix, &br, &bg, &bb);
			*pix = rgb565_pack(blend_chan(fr, br, a),
					   blend_chan(fg, bg, a),
					   blend_chan(fb, bb, a));
		}
	}
}
