# P2c 真 LVGL draw-unit 挂接

> 日期：2026-08-16  
> 前置：`modules/lib/gui/lvgl` @ `bbedf265…`；P2b vfont 骨架通过

## 目标

- Zephyr `CONFIG_LVGL` + `zephyr,dummy-dc`（64×64，无面板）
- `lv_draw_create_unit` 注册 `vfont_hw`（`evaluate_cb` / `dispatch_cb`）
- 保留 IP A8 + RGB565 soft-golden

验收：`PASS: font_vec P2c lvgl unit`（`any_eval>0` 且 A8/RGB `bad=0`）

### 板上结果（2026-08-16）

```
lv_draw_unit init ret=0
lvgl letter_eval=0 any_eval=14
a8/rgb bad=0
PASS: font_vec P2c lvgl unit
```

`any_eval=14` 证明 unit 已进入 LVGL finalize 评估链；当前不抢 LETTER（仍由 SW 画 Montserrat）。

## 非目标

FreeType outline → HW 认领 LETTER；物理 LCD/DP。
