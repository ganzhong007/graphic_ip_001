# P2d：TTF/FreeType Outline → font_vec_ip

> 日期：2026-08-16  
> 前置：P2c `vfont_hw`；板上 `VER=00010007`

## 目标

- **不引入 FreeType 库**：用 LVGL 测试里 NotoSansSC ‘A’ 的 FT 轮廓实录（F26.6）
- `font_vec_ft_outline_to_segs`：MOVE/LINE/CONIC/CUBIC/END → `font_vec_seg_t`（Q8.8，Y 翻转，缩放到 32×32）
- IP AA4× 与 soft-golden `bad=0`

验收串口：`PASS: font_vec P2d ft outline IP`

### 板上结果（2026-08-16）

```
ft outline A segs=21
a8 nonzero hw=224 golden=224 bad=0
rgb565 bad=0 unit=vfont_hw
PASS: font_vec P2d ft outline IP
```

## 关键文件

| 文件 | 作用 |
|------|------|
| `zephyr/include/font_vec_ft_outline.h` | 事件类型 + converter / glyph_A API |
| `zephyr/lib/font_vec_draw/font_vec_ft_outline.c` | F26.6 → Q8.8 segs |
| `zephyr/lib/font_vec_draw/font_vec_glyph_A_outline.c` | 烘焙点表（同源 `test_freetype_outline.c`） |
| `zephyr_apps/font_vec_probe/src/main.c` | 探针改用 glyph A |

## 非目标

- west FreeType / `LV_USE_FREETYPE` / 文件系统加载 `.ttf`
- `vfont_hw` 认领 LETTER（仍观察；Montserrat 由 SW 画）
- 改 RTL / bitstream

## 下一步

west 引入 FreeType → `LV_USE_FREETYPE` → `lv_freetype_font_create(..., OUTLINE)` → 同一 converter 挂 `lv_freetype_outline_add_event` → `vfont_hw` 认领 `LETTER`。
