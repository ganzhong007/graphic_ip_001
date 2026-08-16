/* SPDX-License-Identifier: Apache-2.0 */
#ifndef FONT_VEC_LV_DRAW_H
#define FONT_VEC_LV_DRAW_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Register Font Vector as an LVGL draw unit (VECTOR LETTER/LABEL via FreeType
 * outline events). Call after LVGL is initialized.
 */
int font_vec_lv_draw_unit_init(void);

/** LETTER/LABEL evaluate_cb invocation count (for probe). */
uint32_t font_vec_lv_draw_letter_eval_count(void);

/** Any draw-task evaluate_cb count (proves unit is in LVGL pipeline). */
uint32_t font_vec_lv_draw_any_eval_count(void);

/** VECTOR glyphs rasterized via Font Vector IP (dispatch path). */
uint32_t font_vec_lv_draw_hw_letter_count(void);

/** Successful A8→layer blends via lv_draw_sw_blend. */
uint32_t font_vec_lv_draw_layer_blend_count(void);

#ifdef __cplusplus
}
#endif

#endif /* FONT_VEC_LV_DRAW_H */
