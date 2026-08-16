# P2a draw_buf 软混（LVGL 路径前置）

> 日期：2026-08-16  
> 前置：P1e `VER=0x00010007` 自适应 Flatten 通过

## 目标

设计文档 P2「先软混到 C」：

1. `font_vec_draw_a8()`：`virt→phys` + flush → IP IRQ → invalidate（等同写 `lv_draw_buf` A8）
2. `font_vec_blend_a8_rgb565()`：CPU 把 A8 mask 混到 RGB565 canvas

验收：`PASS: font_vec P2 draw_buf blend`（A8 与 RGB565 相对 soft-golden 均为 `bad=0`）。  
IP 仍为 P1e，不改 RTL。

### 板上结果（2026-08-16）

```
VER=00010007 a8 bad=0 rgb565 bad=0
PASS: font_vec P2 draw_buf blend
```

## 非目标（P2b+）

- west 拉取 LVGL 9.x + 正式 `lv_draw_unit`
- 显示控制器 / 800×600 FB
- FreeType outline 供给
