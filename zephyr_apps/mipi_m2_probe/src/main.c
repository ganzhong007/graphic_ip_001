#include <zephyr/kernel.h>
#include <zephyr/sys/printk.h>
#include <zephyr/sys/sys_io.h>
#include <zephyr/sys/device_mmio.h>
#include <zephyr/cache.h>
#include <string.h>

/*
 * M2 probe: fill 720x1280 RGB888 DDR FB and start axi_vdma MM2S @ 0x80030000.
 * AArch64 requires device_map() for PL MMIO (same as font_vec/wp3d drivers).
 */

#define VDMA_PHYS     0x80030000ull
#define VDMA_SIZE     0x10000u
#define FB_W          720u
#define FB_H          1280u
#define FB_BPP        3u
#define FB_STRIDE     (FB_W * FB_BPP)
#define FB_BYTES      (FB_STRIDE * FB_H)
#define HSIZE_BYTES   FB_STRIDE

#define MM2S_VDMACR           0x00u
#define MM2S_VDMASR           0x04u
#define MM2S_VSIZE            0x50u
#define MM2S_HSIZE            0x54u
#define MM2S_FRMDLY_STRIDE    0x58u
#define MM2S_START_ADDRESS    0x5Cu

static uint8_t s_fb[FB_BYTES] __aligned(64);
static mm_reg_t s_vdma;

static void vdma_write(uint32_t off, uint32_t v)
{
	sys_write32(v, s_vdma + off);
}

static uint32_t vdma_read(uint32_t off)
{
	return sys_read32(s_vdma + off);
}

static uint32_t ptr_to_pa32(void *p)
{
	return (uint32_t)k_mem_phys_addr(p);
}

static void fill_colorbar(void)
{
	uint32_t x, y, band;
	static const uint8_t bars[8][3] = {
		{0xFF, 0xFF, 0xFF},
		{0xFF, 0xFF, 0x00},
		{0x00, 0xFF, 0xFF},
		{0x00, 0xFF, 0x00},
		{0xFF, 0x00, 0xFF},
		{0xFF, 0x00, 0x00},
		{0x00, 0x00, 0xFF},
		{0x00, 0x00, 0x00},
	};

	for (y = 0; y < FB_H; y++) {
		for (x = 0; x < FB_W; x++) {
			band = (x * 8u) / FB_W;
			if (band > 7u) {
				band = 7u;
			}
			s_fb[(y * FB_STRIDE) + x * 3u + 0u] = bars[band][0];
			s_fb[(y * FB_STRIDE) + x * 3u + 1u] = bars[band][1];
			s_fb[(y * FB_STRIDE) + x * 3u + 2u] = bars[band][2];
		}
	}
}

int main(void)
{
	uint32_t pa32;
	uint32_t sr;

	device_map(&s_vdma, (uintptr_t)VDMA_PHYS, VDMA_SIZE, K_MEM_CACHE_NONE);
	printk("mipi M2: vdma phys=%08x virt=%p fb=%ux%u stride=%u\n",
	       (uint32_t)VDMA_PHYS, (void *)s_vdma, FB_W, FB_H, FB_STRIDE);

	fill_colorbar();
	sys_cache_data_flush_range(s_fb, sizeof(s_fb));
	pa32 = ptr_to_pa32(s_fb);
	printk("mipi M2: fb_pa=%08x\n", pa32);

	/* Give clk_wiz / LCM init a moment */
	k_msleep(500);

	vdma_write(MM2S_VDMACR, 0x4u);
	k_msleep(10);
	vdma_write(MM2S_VDMACR, 0x0u);

	vdma_write(MM2S_START_ADDRESS, pa32);
	vdma_write(MM2S_FRMDLY_STRIDE, FB_STRIDE);
	vdma_write(MM2S_HSIZE, HSIZE_BYTES);
	vdma_write(MM2S_VDMACR, 0x3u); /* Circular | RS */
	vdma_write(MM2S_VSIZE, FB_H);

	k_msleep(100);
	sr = vdma_read(MM2S_VDMASR);
	printk("mipi M2: VDMASR=%08x VDMACR=%08x\n",
	       sr, vdma_read(MM2S_VDMACR));

	if (sr & 0x1u) {
		printk("FAIL: mipi M2 VDMA halted SR=%08x\n", sr);
		return 1;
	}

	printk("PASS: mipi M2 vdma started (expect color bars on panel)\n");
	while (1) {
		k_msleep(1000);
	}
	return 0;
}
