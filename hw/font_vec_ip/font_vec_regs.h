/* Font Vector IP register map — ZU15EG_FontVector_IP_Design § regs
 * Shared by RTL, Zephyr driver, and host tools.
 */
#ifndef FONT_VEC_REGS_H
#define FONT_VEC_REGS_H

#ifdef __cplusplus
extern "C" {
#endif

#define FONT_VEC_ID_VALUE          0x46564543u /* 'FVEC' */
#define FONT_VEC_VER_P0            0x00010001u /* master A8 solid fill */
#define FONT_VEC_VER_P1A           0x00010003u /* LINE EE + multicycle xing */
#define FONT_VEC_VER_P1B           0x00010005u /* QUAD/CUBIC flatten depth-fixed */
#define FONT_VEC_VER_P1C           0x00010006u /* coverage AA Q8.8 edges + subsample */
#define FONT_VEC_VER_P1E           0x00010007u /* adaptive FLAT_TOL mid-chord */

#define FONT_VEC_REG_ID            0x000u
#define FONT_VEC_REG_VER           0x004u
#define FONT_VEC_REG_CTRL          0x008u
#define FONT_VEC_REG_STATUS        0x00Cu
#define FONT_VEC_REG_OUTLINE_LO    0x010u
#define FONT_VEC_REG_OUTLINE_HI    0x014u
#define FONT_VEC_REG_OUTLINE_BYTES 0x018u
#define FONT_VEC_REG_SEG_COUNT     0x01Cu
#define FONT_VEC_REG_DST_LO        0x020u
#define FONT_VEC_REG_DST_HI        0x024u
#define FONT_VEC_REG_DST_STRIDE    0x028u
#define FONT_VEC_REG_DST_CF        0x02Cu
#define FONT_VEC_REG_DST_W         0x030u
#define FONT_VEC_REG_DST_H         0x034u
#define FONT_VEC_REG_ORIGIN_X      0x038u
#define FONT_VEC_REG_ORIGIN_Y      0x03Cu
#define FONT_VEC_REG_BBOX_X0       0x040u
#define FONT_VEC_REG_BBOX_Y0       0x044u
#define FONT_VEC_REG_BBOX_X1       0x048u
#define FONT_VEC_REG_BBOX_Y1       0x04Cu
#define FONT_VEC_REG_COLOR         0x050u
#define FONT_VEC_REG_OPA           0x054u
#define FONT_VEC_REG_AA_MODE       0x058u
#define FONT_VEC_REG_FILL_RULE     0x05Cu
#define FONT_VEC_REG_FLAT_TOL      0x060u
#define FONT_VEC_REG_FLAGS         0x064u
#define FONT_VEC_REG_PERF_CYCLES   0x080u

/* CTRL */
#define FONT_VEC_CTRL_START        (1u << 0)
#define FONT_VEC_CTRL_ABORT        (1u << 1)
#define FONT_VEC_CTRL_IRQ_EN       (1u << 2)
#define FONT_VEC_CTRL_IRQ_CLR      (1u << 3)

/* STATUS */
#define FONT_VEC_STATUS_BUSY       (1u << 0)
#define FONT_VEC_STATUS_DONE       (1u << 1)
#define FONT_VEC_STATUS_ERR        (1u << 2)
#define FONT_VEC_STATUS_ERR_SHIFT  8
#define FONT_VEC_STATUS_ERR_MASK   (0xFFu << FONT_VEC_STATUS_ERR_SHIFT)

/* DST_CF */
#define FONT_VEC_CF_A8             0u
#define FONT_VEC_CF_RGB565         1u
#define FONT_VEC_CF_ARGB8888       2u

/* AA_MODE */
#define FONT_VEC_AA_1X             0u
#define FONT_VEC_AA_4X             1u
#define FONT_VEC_AA_8X             2u

/* FILL_RULE */
#define FONT_VEC_FILL_ODD_EVEN     0u
#define FONT_VEC_FILL_NON_ZERO     1u

/* FLAGS */
#define FONT_VEC_FLAG_CLEAR_DST_BBOX (1u << 0)
#define FONT_VEC_FLAG_BLEND_ENABLE   (1u << 1)

#ifdef __cplusplus
}
#endif

#endif /* FONT_VEC_REGS_H */
