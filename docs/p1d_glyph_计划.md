# P1d 单字形 A8 验收（设计文档收口）

> 日期：2026-08-16  
> 前置：P1c `VER=0x00010006` 覆盖率 AA 像素级通过

## 目标

在已有 Flatten + EE + Coverage 管线上，用更接近字形的轮廓（含 **CUBIC**）做 4× AA soft-golden 比对。

验收串（设计文档）：`PASS: font_vec P1 glyph A8`  
IP 仍为 P1c：`VER=0x00010006`（本切片不改 RTL）。

### 板上结果（2026-08-16）

```
VER=00010006 nonzero hw=282 golden=282 bad=0
PASS: font_vec P1 glyph A8
```

PNG：`vivado_font_vec/out/p1_glyph_render_hw_x16.png`。

## 探针轮廓

风格化 **“D”**：左竖 + 底/顶横 + 右侧 CUBIC 鼓肚；`AA_MODE=4×`。

## 非目标

自适应 `FLAT_TOL`、NonZero、LVGL（P2）、FSBL/`BOOT.BIN`。
