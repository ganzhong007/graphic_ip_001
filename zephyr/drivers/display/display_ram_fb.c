/*
 * Copyright (c) 2026
 * SPDX-License-Identifier: Apache-2.0
 *
 * DDR RAM framebuffer — real Zephyr display (not dummy). LVGL writes here;
 * probe can dump/inspect. Physical DP TX can DMA this buffer after PS DP is
 * enabled in the bitstream.
 */
#define DT_DRV_COMPAT vg_ram_fb

#include <errno.h>
#include <string.h>

#include <zephyr/device.h>
#include <zephyr/drivers/display.h>
#include <zephyr/kernel.h>
#include <zephyr/sys/util.h>

struct ram_fb_config {
	uint16_t height;
	uint16_t width;
	uint8_t *fb;
	size_t fb_size;
};

struct ram_fb_data {
	enum display_pixel_format pf;
};

static int ram_fb_blanking_on(const struct device *dev)
{
	ARG_UNUSED(dev);
	return 0;
}

static int ram_fb_blanking_off(const struct device *dev)
{
	ARG_UNUSED(dev);
	return 0;
}

static void *ram_fb_get_framebuffer(const struct device *dev)
{
	const struct ram_fb_config *cfg = dev->config;

	return cfg->fb;
}

static int ram_fb_write(const struct device *dev, const uint16_t x,
			const uint16_t y,
			const struct display_buffer_descriptor *desc,
			const void *buf)
{
	const struct ram_fb_config *cfg = dev->config;
	struct ram_fb_data *data = dev->data;
	const uint8_t *src = buf;
	uint8_t bpp;
	uint16_t row;
	size_t dst_stride;
	size_t src_stride;
	size_t copy_w;

	if (desc == NULL || buf == NULL) {
		return -EINVAL;
	}
	if (desc->width > desc->pitch || x + desc->width > cfg->width ||
	    y + desc->height > cfg->height) {
		return -EINVAL;
	}

	switch (data->pf) {
	case PIXEL_FORMAT_ARGB_8888:
		bpp = 4;
		break;
	case PIXEL_FORMAT_RGB_888:
		bpp = 3;
		break;
	case PIXEL_FORMAT_RGB_565:
		bpp = 2;
		break;
	default:
		return -ENOTSUP;
	}

	dst_stride = (size_t)cfg->width * bpp;
	src_stride = (size_t)desc->pitch * bpp;
	copy_w = (size_t)desc->width * bpp;

	for (row = 0; row < desc->height; row++) {
		uint8_t *dst = cfg->fb + ((size_t)(y + row) * dst_stride) +
			       ((size_t)x * bpp);

		memcpy(dst, src + (size_t)row * src_stride, copy_w);
	}
	return 0;
}

static void ram_fb_get_capabilities(const struct device *dev,
				    struct display_capabilities *cap)
{
	const struct ram_fb_config *cfg = dev->config;
	struct ram_fb_data *data = dev->data;

	memset(cap, 0, sizeof(*cap));
	cap->x_resolution = cfg->width;
	cap->y_resolution = cfg->height;
	cap->supported_pixel_formats = PIXEL_FORMAT_ARGB_8888 |
				       PIXEL_FORMAT_RGB_888 |
				       PIXEL_FORMAT_RGB_565;
	cap->current_pixel_format = data->pf;
	cap->screen_info = 0;
}

static int ram_fb_set_pixel_format(const struct device *dev,
				   const enum display_pixel_format pf)
{
	struct ram_fb_data *data = dev->data;

	if (pf != PIXEL_FORMAT_ARGB_8888 && pf != PIXEL_FORMAT_RGB_888 &&
	    pf != PIXEL_FORMAT_RGB_565) {
		return -ENOTSUP;
	}
	data->pf = pf;
	return 0;
}

static int ram_fb_init(const struct device *dev)
{
	const struct ram_fb_config *cfg = dev->config;
	struct ram_fb_data *data = dev->data;

	data->pf = PIXEL_FORMAT_ARGB_8888;
	memset(cfg->fb, 0, cfg->fb_size);
	return 0;
}

static DEVICE_API(display, ram_fb_api) = {
	.blanking_on = ram_fb_blanking_on,
	.blanking_off = ram_fb_blanking_off,
	.write = ram_fb_write,
	.get_capabilities = ram_fb_get_capabilities,
	.set_pixel_format = ram_fb_set_pixel_format,
	.get_framebuffer = ram_fb_get_framebuffer,
};

#define RAM_FB_DEFINE(n)                                                       \
	static uint8_t ram_fb_buf_##n[DT_INST_PROP(n, width) *                  \
				      DT_INST_PROP(n, height) * 4u]            \
		__aligned(64);                                                 \
	static const struct ram_fb_config ram_fb_cfg_##n = {                   \
		.width = DT_INST_PROP(n, width),                               \
		.height = DT_INST_PROP(n, height),                             \
		.fb = ram_fb_buf_##n,                                          \
		.fb_size = sizeof(ram_fb_buf_##n),                             \
	};                                                                     \
	static struct ram_fb_data ram_fb_data_##n;                             \
	DEVICE_DT_INST_DEFINE(n, ram_fb_init, NULL, &ram_fb_data_##n,          \
			      &ram_fb_cfg_##n, POST_KERNEL,                    \
			      CONFIG_DISPLAY_INIT_PRIORITY, &ram_fb_api);

DT_INST_FOREACH_STATUS_OKAY(RAM_FB_DEFINE)
