# P2e：FreeType OUTLINE → vfont_hw 认领 LETTER

> 日期：2026-08-16  
> 前置：P2d converter；板上 `VER=00010007`

## 目标

- Vendor 精简 FreeType（`vg_font/zephyr/lib/freetype`，VER-2-14-3）
- MEMFS 内嵌 Roboto-Regular.ttf（无 SD）
- `lv_freetype_outline_add_event` → `font_vec_ft_outline` → IP
- `vfont_hw` preference **70** 认领 VECTOR LABEL/LETTER

验收：`PASS: font_vec P2e freetype LETTER`

### 板上结果（2026-08-16）

```
ft font=… ttf_size=515100
lvgl letter_eval=7 any_eval=18 hw_letter=7
glyph A format=26 path=… ev_n=14
ft live A segs=16
a8 nonzero hw=246 golden=246 bad=0
rgb565 bad=0
PASS: font_vec P2e freetype LETTER
```

## 关键文件（要点）

| 路径 | 作用 |
|------|------|
| `zephyr/lib/freetype/` | 精简 FT 源 + CMake/Kconfig |
| `zephyr/lib/font_vec_draw/font_vec_lv_draw.c` | outline 事件 + 认领 + HW 光栅 |
| `zephyr_apps/font_vec_probe/src/roboto_regular_ttf.*` | 内嵌 TTF |
| `prj.conf` | `LV_USE_FREETYPE` + MEMFS + 内存加大 |

## 工程注意

- 全局 `FT2_BUILD_LIBRARY`：否则 `fterrors.h` 会 `#undef FT_ERR_PREFIX`，`lv_ftsystem` 无法编译。
- `ftoption_zephyr.h`：关 `ERROR_STRINGS` / `USE_PNG`。
- Zephyr LVGL 已在 `lv_init` 调 `lv_freetype_init`；探针勿当失败。
- LVGL `lv_ftsystem.c` 另加了 `FT_ERR_PREFIX` 兜底（与上互补）。

## 非目标

SD 加载、Noto 全量、ThorVG、改 RTL。
