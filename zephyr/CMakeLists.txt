# Copyright (c) 2026
# SPDX-License-Identifier: Apache-2.0

add_subdirectory_ifdef(CONFIG_FONT_VEC_IP drivers/misc/font_vec_ip)
add_subdirectory_ifdef(CONFIG_WP3D_RENDER_IP drivers/misc/wp3d_render_ip)
add_subdirectory_ifdef(CONFIG_FONT_VEC_DRAW lib/font_vec_draw)
add_subdirectory_ifdef(CONFIG_FONT_VEC_FREETYPE lib/freetype)
add_subdirectory_ifdef(CONFIG_FONT_VEC_RAM_FB drivers/display)

zephyr_include_directories(include)
zephyr_include_directories(../hw/font_vec_ip)
zephyr_include_directories(../hw/wp3d_render_ip)
