# P2b vfont draw-unit 骨架

> 日期：2026-08-16  
> 前置：P2a `PASS: font_vec P2 draw_buf blend`

## 目标

设计文档 LVGL Draw Unit 控制流（`evaluate_cb` → `dispatch_cb` → IP A8 → 软混），在 **尚未拉取 LVGL 模块** 时用同形 API 板验。

- `font_vec_vfont_unit_init` / `font_vec_vfont_run_task`
- LETTER 任务：prefer → `font_vec_draw_a8` → `font_vec_blend_a8_rgb565`

验收：`PASS: font_vec P2b vfont unit`

### 板上结果（2026-08-16）

```
VER=00010007 a8 bad=0 rgb565 bad=0
PASS: font_vec P2b vfont unit
```

## 阻塞（真 LVGL）

本机 `west update lvgl` 需访问 GitHub（`zephyrproject-rtos/lvgl`），当前网络不可达。空目录已初始化在  
`zephyrproject/modules/lib/gui/lvgl`。网络恢复后：

```powershell
cd C:\Users\EDY\Documents\openproj001\vg\zephyrproject
west update lvgl
```

再把 `evaluate_cb`/`dispatch_cb` 挂到 `lv_draw_create_unit()`。

## 非目标

显示控制器、FreeType outline、完整 `lv_label`。
