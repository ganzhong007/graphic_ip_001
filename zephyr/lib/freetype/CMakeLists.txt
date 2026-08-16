# Copyright (c) 2026
# SPDX-License-Identifier: Apache-2.0
#
# FreeType slim build matching LVGL docs (freetype.mdx).
# Uses LVGL ftmodule.h + local ftoption_zephyr.h (ERROR_STRINGS off).
# Excludes FreeType ftsystem.c (LV_FREETYPE_USE_LVGL_PORT).

if(NOT CONFIG_FONT_VEC_FREETYPE)
  return()
endif()

set(FT_ROOT ${CMAKE_CURRENT_SOURCE_DIR}/src)
get_filename_component(LVGL_DIR "${ZEPHYR_BASE}/../modules/lib/gui/lvgl" ABSOLUTE)

zephyr_include_directories(${FT_ROOT}/include)
zephyr_include_directories(${LVGL_DIR}/src)
zephyr_include_directories(${CMAKE_CURRENT_SOURCE_DIR})

# Apply to FreeType consumers (LVGL wrapper + this library).
# FT2_BUILD_LIBRARY keeps FT_ERR_PREFIX after fterrors.h (needed by lv_ftsystem).
zephyr_compile_definitions(
  FT2_BUILD_LIBRARY
  FT_CONFIG_MODULES_H=<libs/freetype/ftmodule.h>
  FT_CONFIG_OPTIONS_H=<ftoption_zephyr.h>
)

zephyr_library_named(font_vec_freetype)
zephyr_library_sources(
  ${FT_ROOT}/src/base/ftbase.c
  ${FT_ROOT}/src/base/ftbitmap.c
  ${FT_ROOT}/src/base/ftdebug.c
  ${FT_ROOT}/src/base/ftglyph.c
  ${FT_ROOT}/src/base/ftinit.c
  ${FT_ROOT}/src/base/ftmm.c
  ${FT_ROOT}/src/base/ftstroke.c
  ${FT_ROOT}/src/cache/ftcache.c
  ${FT_ROOT}/src/gzip/ftgzip.c
  ${FT_ROOT}/src/sfnt/sfnt.c
  ${FT_ROOT}/src/smooth/smooth.c
  ${FT_ROOT}/src/truetype/truetype.c
)

zephyr_library_compile_options(
  -Wno-unused-parameter
  -Wno-unused-variable
  -Wno-type-limits
)
