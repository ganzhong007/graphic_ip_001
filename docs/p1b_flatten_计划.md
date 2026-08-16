# P1b Flatten（QUAD/CUBIC）实施摘记

> 日期：2026-08-16  
> 前置：P1a 像素级通过（`VER=0x00010003`，见 [`p1a_timing_像素级记录.md`](p1a_timing_像素级记录.md)）

## 目标

`OP_QUAD` / `OP_CUBIC` 不再报 `SEG_FMT`；按 `FLAT_TOL`（Q8.8）自适应细分 → 直线边 → 既有 EE 扫描。

验收串：`PASS: font_vec P1b QUAD flatten`  
`VER=0x00010005`（depth-fixed）。**板上已通过**（`bad=0`，`filled=188`）。

## 算法（软硬一致）

- 坐标保持 **Q8.8**；建边时 `>>>8` 取像素。
- **固定深度细分**：`depth >= 3` 再出直线边（每条曲线最多 8 段）；首轮板上用此规则避开平直度组合乘法问题。
- `FLAT_TOL` 寄存器仍写入，后续可再启用自适应。
- 边表满 → `ERR_EDGE_OVF(4)`。

`VER`：`0x00010005`（depth-fixed）。

## 探针轮廓

带一条 QUAD 顶边的闭合路径 + soft golden（同算法）像素级比对；保留 `BEGIN_A8` 拉图。

## 非目标（留给 P1c）

Coverage AA、NonZero、更大边表。
