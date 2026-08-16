# P1c Coverage AA 实施摘记

> 日期：2026-08-16  
> 前置：P1b `VER=0x00010005` 像素级通过

## 目标

- `AA_MODE=0`（1×）：像素中心采样，行为与 P1b 一致（α=`OPA` 映射后的 `start_alpha`）。
- `AA_MODE=1`（4×）：每整数行 4 个 Y 子采样，覆盖计数 → α=`cov*255/4` 再×`OPA`。
- `AA_MODE=2`（8×）：同上，N=8（可与 4× 共用通路）。

验收：`PASS: font_vec P1c coverage AA`，`VER=0x00010006`，4× 下 soft-golden 像素级或可接受误差。

### 板上结果（2026-08-16）

```
VER=00010006 nonzero hw=196 golden=196 bad=0
PASS: font_vec P1c coverage AA
```

PNG：`vivado_font_vec/out/p1c_render_hw_x16.png`（impl WNS≈+4.5 ns）。

## RTL 要点

1. 边端点改为 **Q8.8**（Flatten/LINE/CLOSE 不再 `>>>8` 入库）。
2. 1×：`sample_y = (scan_y<<8)+0x80`；求交后 span `[floor(lo), floor(hi))`。
3. 4×/8×：对子采样累加 `cover[x]`，再按行写出可变 α（禁 word 合并或仅同 α 合并）。
4. 求交仍用垂直快路径 / `ST_SCAN_DIV`。

## 探针

同一 QUAD 轮廓，`aa_mode=4x`，soft 镜像 coverage；`BEGIN_A8` 拉图对比。
