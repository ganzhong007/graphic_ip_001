/* WP3D Render IP (AuraCore) — register map
 * Shared by RTL, Zephyr driver, and host tools.
 */
#ifndef WP3D_REGS_H
#define WP3D_REGS_H

#ifdef __cplusplus
extern "C" {
#endif

#define WP3D_ID_VALUE              0x57503344u /* 'WP3D' */
#define WP3D_VER_D4A               0x00010008u /* D4a: token weights + ATW */
#define WP3D_VER_D3A               WP3D_VER_D4A
#define WP3D_VER_D2B               WP3D_VER_D4A
#define WP3D_VER_D2A               WP3D_VER_D4A
#define WP3D_VER_D1A               WP3D_VER_D4A
#define WP3D_VER_D0C               WP3D_VER_D4A
#define WP3D_VER_D0B               WP3D_VER_D4A
#define WP3D_VER_D0                WP3D_VER_D4A

#define WP3D_REG_ID                0x000u
#define WP3D_REG_VER               0x004u
#define WP3D_REG_CTRL              0x008u
#define WP3D_REG_STATUS            0x00Cu
#define WP3D_REG_IRQ_STATUS        0x010u
#define WP3D_REG_PERF_CYCLES       0x014u
#define WP3D_REG_FRAME_HZ          0x018u

#define WP3D_REG_DST_LO            0x040u
#define WP3D_REG_DST_HI            0x044u
#define WP3D_REG_DST_STRIDE        0x048u
#define WP3D_REG_DST_CF            0x04Cu
#define WP3D_REG_DST_W             0x050u
#define WP3D_REG_DST_H             0x054u
#define WP3D_REG_ORIGIN_X          0x058u
#define WP3D_REG_ORIGIN_Y          0x05Cu

#define WP3D_REG_DISP_MODE         0x080u
#define WP3D_REG_DEPTH_FOG         0x084u
#define WP3D_REG_GLOW_RADIUS       0x088u
#define WP3D_REG_TOKEN_WEIGHT      0x08Cu
#define WP3D_REG_COMPOSE           0x090u
#define WP3D_REG_FLAGS             0x094u

#define WP3D_REG_M00               0x0C0u
#define WP3D_REG_M01               0x0C4u
#define WP3D_REG_M02               0x0C8u
#define WP3D_REG_M03               0x0CCu
#define WP3D_REG_M10               0x0D0u
#define WP3D_REG_M11               0x0D4u
#define WP3D_REG_M12               0x0D8u
#define WP3D_REG_M13               0x0DCu
#define WP3D_REG_M20               0x0E0u
#define WP3D_REG_M21               0x0E4u
#define WP3D_REG_M22               0x0E8u
#define WP3D_REG_M23               0x0ECu

#define WP3D_REG_VTX_LO            0x100u
#define WP3D_REG_VTX_HI            0x104u
#define WP3D_REG_VTX_COUNT         0x108u
#define WP3D_REG_EDGE_LO           0x10Cu
#define WP3D_REG_EDGE_HI           0x110u
#define WP3D_REG_EDGE_COUNT        0x114u
#define WP3D_REG_WIRE_QUOTA        0x118u
#define WP3D_REG_EDGE_DIRTY        0x11Cu

#define WP3D_REG_PRT_LO            0x140u
#define WP3D_REG_PRT_HI            0x144u
#define WP3D_REG_PRT_CAPACITY      0x148u
#define WP3D_REG_PRT_QUOTA         0x14Cu
#define WP3D_REG_PRT_SLAB_MASK0    0x150u
#define WP3D_REG_PRT_SLAB_MASK1    0x154u
#define WP3D_REG_EMIT_CAP          0x158u
#define WP3D_REG_STEP_DT           0x15Cu

#define WP3D_REG_STAT_WF_DONE      0x180u
#define WP3D_REG_STAT_WF_DROP      0x184u
#define WP3D_REG_STAT_PT_DONE      0x188u
#define WP3D_REG_STAT_PT_DROP      0x18Cu
#define WP3D_REG_STAT_TOKENS_W     0x190u
#define WP3D_REG_STAT_TOKENS_P     0x194u
#define WP3D_REG_STAT_PIX_WRITES   0x198u
#define WP3D_REG_STAT_FLAGS        0x19Cu

#define WP3D_REG_ATW_YAW           0x1C0u
#define WP3D_REG_ATW_PITCH         0x1C4u
#define WP3D_REG_ATW_MAX_PX        0x1C8u
#define WP3D_REG_ATW_CTRL          0x1CCu

/* CTRL */
#define WP3D_CTRL_START            (1u << 0)
#define WP3D_CTRL_ABORT            (1u << 1)
#define WP3D_CTRL_IRQ_EN           (1u << 2)
#define WP3D_CTRL_IRQ_CLR          (1u << 3)
#define WP3D_CTRL_EN_WIRE          (1u << 4)
#define WP3D_CTRL_EN_PARTICLE      (1u << 5)
#define WP3D_CTRL_EN_ATW           (1u << 6)
#define WP3D_CTRL_CLEAR_FB         (1u << 7)

/* STATUS */
#define WP3D_STATUS_BUSY           (1u << 0)
#define WP3D_STATUS_DONE           (1u << 1)
#define WP3D_STATUS_ERR            (1u << 2)
#define WP3D_STATUS_ERR_SHIFT      8
#define WP3D_STATUS_ERR_MASK       (0xFFu << WP3D_STATUS_ERR_SHIFT)
#define WP3D_STATUS_OVERRUN_W      (1u << 16)
#define WP3D_STATUS_OVERRUN_P      (1u << 17)

/* DST_CF */
#define WP3D_CF_A8                 0u
#define WP3D_CF_RGB565             1u
#define WP3D_CF_ARGB8888           2u

/* DISP_MODE */
#define WP3D_MODE_MONO_4BIT        0u
#define WP3D_MODE_COLOR_24BIT      1u

/* FLAGS */
#define WP3D_FLAG_CLEAR_FULL       (1u << 0)
#define WP3D_FLAG_HOLLOW_Z_EN      (1u << 1)
#define WP3D_FLAG_POINT_Z_EN       (1u << 2)
#define WP3D_FLAG_STEP_P_EN        (1u << 3)

#define WP3D_STAT_FLAG_ATW         (1u << 0)

/* COMPOSE */
#define WP3D_COMPOSE_WIRE_THEN_P   0u
#define WP3D_COMPOSE_P_THEN_WIRE   1u
#define WP3D_COMPOSE_Z_BUCKET      2u

#ifdef __cplusplus
}
#endif

#endif /* WP3D_REGS_H */
