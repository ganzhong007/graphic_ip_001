# P1e 自适应 FLAT_TOL 实施摘记

> 日期：2026-08-16  
> 前置：P1 glyph A8 通过（`VER=0x00010006`）

## 目标

按 `FLAT_TOL`（Q8.8）自适应细分曲线；硬上限 `MAX_FLAT_DEPTH=5`。  
平直度：**L∞ 中点弦偏差**（仅加减/绝对值，无乘法）。

- QUAD：控制点相对 `(P0+P2)/2` 的 `|dx|,|dy| ≤ tol`
- CUBIC：两控制点相对 `(P0+P3)/2` 均满足上式

验收：`PASS: font_vec P1e adaptive flat`，`VER=0x00010007`，soft-golden `bad=0`。

### 板上结果（2026-08-16）

```
VER=00010007 nonzero hw=286 golden=286 bad=0
PASS: font_vec P1e adaptive flat
```

PNG：`vivado_font_vec/out/p1e_render_hw_x16.png`（WNS≈+2.2 ns）。

## 探针

沿用风格化 “D”（LINE+CUBIC）+ AA 4×；soft 与 RTL 同规则。
