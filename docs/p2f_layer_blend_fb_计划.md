# P2f：layer blend + RAM framebuffer 真显示

> 日期：2026-08-16  
> 前置：P2e `PASS: font_vec P2e freetype LETTER`；板上 `VER=00010007`

## 目标

1. **真正画进 LVGL layer**  
   `lv_freetype_outline_get_scale` + glyph metrics → IP A8 mask → `lv_draw_sw_blend` 写入 layer。
2. **真显示（相对 dummy）**  
   用 DDR `vg,ram-fb` 替换 `zephyr,dummy-dc`；LVGL flush 写入可检查的帧缓冲。  
   （当前 bitstream **未**开 PS DisplayPort；物理 Mini-DP 需后续 Vivado 开 DP + DPDMA。）

验收：`PASS: font_vec P2f layer blend FB`  
条件：`hw_letter>0`、`layer_blend>0`、framebuffer 中偏红像素 `redish>10`。

### 板上结果（2026-08-16）

```
display 320x240 pf=8 fb=…
eval letter=1 any=2 hw=1 blend=1
fb nonzero=210 redish=210
PASS: font_vec P2f layer blend FB
```

## 关键文件

| 路径 | 作用 |
|------|------|
| `zephyr/lib/font_vec_draw/font_vec_lv_draw.c` | metrics→IP→`lv_draw_sw_blend` |
| `zephyr/lib/font_vec_draw/font_vec_ft_outline.c` | `font_vec_ft_outline_to_segs_metrics()` |
| `zephyr/drivers/display/display_ram_fb.c` | DDR RAM FB 驱动 |
| `zephyr/dts/bindings/display/vg,ram-fb.yaml` | DT binding |
| `zephyr_apps/font_vec_probe/boards/zynqmp_apu.overlay` | `zephyr,display = &ram_fb`（320×240） |
| `zephyr_apps/font_vec_probe/src/main.c` | P2f 验收 |

## 非目标

物理 DP/HDMI 出图、改 RTL、多字串/字库裁剪。
