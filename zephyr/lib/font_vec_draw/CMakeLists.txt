# Copyright (c) 2026
# SPDX-License-Identifier: Apache-2.0

zephyr_library()
zephyr_library_sources(font_vec_draw.c)
zephyr_library_sources(font_vec_vfont.c)
zephyr_library_sources(font_vec_ft_outline.c)
zephyr_library_sources(font_vec_glyph_A_outline.c)
zephyr_library_sources_ifdef(CONFIG_FONT_VEC_LVGL_DRAW_UNIT font_vec_lv_draw.c)
