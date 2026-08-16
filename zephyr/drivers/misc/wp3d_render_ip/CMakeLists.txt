# Copyright (c) 2026
# SPDX-License-Identifier: Apache-2.0

zephyr_library()
zephyr_library_sources(wp3d_render_ip.c)
zephyr_include_directories(${CMAKE_CURRENT_SOURCE_DIR})
zephyr_include_directories(${CMAKE_CURRENT_SOURCE_DIR}/../../../../hw/wp3d_render_ip)
zephyr_include_directories(${CMAKE_CURRENT_SOURCE_DIR}/../../../include)
