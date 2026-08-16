# P1a 时序收敛与像素级验收记录

> 日期：2026-08-16  
> 板卡：ATK-MPSoC P15 / `xczu15eg-ffvb1156-2-i`  
> 相关：`BRINGUP.md`、`docs/p1_flatten_计划.md`

---

## 现象

P1a LINE 光栅在板上曾出现：

- 多数扫描行右边界少 1px（`[8,23)` vs golden `[8,24)`）
- 部分行拖尾到画布右缘（span 被抬到 `fill_w`）
- UART：`filled hw=268 golden=256 bad=52`（采样点仍可 PASS）

行为仿真（xsim）对同一矩形 **像素级 PASS**，说明算法源码本身正确。

## 根因

`ST_SCAN_COL` 对 `xing = x0 + (dx*dy_scan)/dy` 使用 **组合逻辑 32 位除法**，在 `pl_clk0=100 MHz`（周期 10 ns）下关键路径约 30 ns：

| 项 | 旧 bit | 新 bit |
|----|--------|--------|
| WNS | ≈ **-20.4 ns** | ≈ **+5.1 ns** |
| 约束 | Timing **not met** | **met** |
| VER | `0x00010002` | `0x00010003` |

即便垂直边走 `x0==x1 ? x0 : …` 多路选择，综合仍把除法树接到 `xings[]` 的 D 端，时序分析按最坏路径计。

## 修复

1. **去掉** 组合 `/` 与 `xing_x` 组合线网。
2. **垂直边**：同拍写 `xings[] <= col_x0`（本探针矩形只走此路径）。
3. **斜边**：`ST_SCAN_DIV` 多周期恢复式无符号除法（向 0 取整，对齐 Verilog `/`）。
4. 探针验收改回 **`bad==0` 像素级**；UART 仍可 `BEGIN_A8` 拉回 PNG。

## 板上结果（修复后）

```
ID=46564543 VER=00010003
filled hw=256 golden=256 bad=0
PASS: font_vec P1a LINE raster
```

本地图：

- `vivado_font_vec/out/p1a_render_hw_x16.png`
- `vivado_font_vec/out/p1a_render_golden_x16.png`
- 抓取脚本：`scripts/pull_a8_render.py`
- 回归 TB：`hw/tb/tb_p1a_rect.v`

## 复现

```powershell
cd C:\Users\EDY\Documents\openproj001\vg\vg_font\scripts
.\build_font_vec_bitstream.ps1
.\jtag_flash_zephyr_with_bit.ps1
# 另开终端：
python ..\scripts\pull_a8_render.py
```

## 后续

- **P1b**：QUAD/CUBIC Flatten + `FLAT_TOL` / `EDGE_OVF`（斜边会真正跑 `ST_SCAN_DIV`）
- **P1c**：Coverage AA + `OPA`
