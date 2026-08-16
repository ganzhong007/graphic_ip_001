# P1 Flatten + EE + Coverage → 写 A8（实施计划中文稿）

> 依据：`ZU15EG_FontVector_IP_Design.html` 第 4 / 8 / 9 / 16 章  
> 前置：P0 已板上通过（`PASS: font_vec P0 master fill`，`VER=0x00010001`，Master→HP0→DDR）  
> 状态：**P1 已收口并含自适应 Flatten** — 至 P1e `VER=0x00010007`，`PASS: font_vec P1e adaptive flat`。  
> 记录：[`p1a_timing_像素级记录.md`](p1a_timing_像素级记录.md)、[`p1b_flatten_计划.md`](p1b_flatten_计划.md)、[`p1c_coverage_计划.md`](p1c_coverage_计划.md)、[`p1d_glyph_计划.md`](p1d_glyph_计划.md)、[`p1e_adaptive_flat_计划.md`](p1e_adaptive_flat_计划.md)。

---

## 目标

在已有 AXI-Lite + AXI4 Master 写路径之上，实现完整字形光栅化流水线：

`START` → **DMA 读 outline** → **Flatten** → **建 Edge** → **Odd/Even 扫描** → **Coverage AA** → **写 A8** → `DONE` + IRQ。

验收（设计文档）：**单字形正确，AA 可调**。  
建议 UART 通过串：`PASS: font_vec P1 glyph A8`（具体字形与 golden 缓冲在实现时固定）。

```mermaid
flowchart LR
  subgraph ps [PS Zephyr]
    App[font_vec_probe]
    Outl[DDR outline segs]
    Mask[DDR A8 glyph]
  end
  subgraph pl [PL Font Vector IP]
    Lite[AXI-Lite]
    M[AXI4 Master]
    F[Flatten]
    E[Edge/AET]
    C[Coverage]
    W[Writer]
  end
  App -->|MMIO| Lite
  Lite --> F
  F --> E --> C --> W
  M -->|读| Outl
  W -->|写| Mask
  M --- F
  M --- W
```

## 相对 P0 的增量

| 能力 | P0（已完成） | P1（本阶段） |
|------|--------------|--------------|
| Master 写 | 纯色 A8 矩形填充 | 按扫描 span 写 α |
| Master 读 | 无（AR 空闲） | DMA 读 `font_vec_seg_t[]` |
| 算法 | 无 | Flatten + EE + Coverage |
| VER | `0x00010001` | 建议升至 `0x00020000` 或 `0x00010002`（实现时锁定） |
| FILL_RULE | 忽略 | **仅 Odd/Even（0）** |
| DST_CF | A8 | 仍优先 A8；RGB565/ARGB 可后置 |

## 约束（从设计文档锁定）

- Master 仍接 **`S_AXI_HP0_FPD`**；与 Lite 同 `pl_clk0`（现状保持）。
- Outline：定长 **16 B/段**，`OUTLINE_BYTES == SEG_COUNT * 16`。
- 坐标：PS 侧 **Q8.8**（`int16`）；IP 内升 **Q16.16**。
- Flatten：弦高误差 &lt; `FLAT_TOL`（Q8.8，如 `0x0040=0.25px`）；每曲线最大细分数（如 ≤32）；边规范化 `y0 < y1` 并算 `dx/dy`。
- 扫描：Odd/Even 配对填充；P1 **不实现 NonZero**。
- AA：`AA_MODE` 0/1/2 = 1×/4×/8×；α 再乘 `OPA`。
- 边表：BRAM（设计例深度 2048）；溢出 → `ERR_CODE=EDGE_OVF(4)`。
- 错误码沿用：`1=AXI_R 2=AXI_W 3=SEG_FMT 4=EDGE_OVF 5=TIMEOUT 6=BBOX`。

## Outline 格式（`font_vec_seg_t`）

```c
typedef struct __attribute__((packed)) {
    uint8_t op;      /* 0=MOVE 1=LINE 2=QUAD 3=CUBIC 4=CLOSE 5=END */
    uint8_t flags;   /* bit0=绝对坐标，默认 1 */
    int16_t x0, y0;  /* LINE/MOVE 终点等 */
    int16_t x1, y1;  /* QUAD/CUBIC 控制点 c1 */
    int16_t x2, y2;  /* CUBIC c2；QUAD 不用则 0 */
    uint16_t reserved;
} font_vec_seg_t; /* 16 bytes */
```

轮廓：`MOVE` 开始 → … → `CLOSE` 闭合 → 缓冲末尾 `END`。

## IP 状态机（设计原文）

`Idle → Fetch → Flatten → BuildEdge → ScanSetup → ScanY{ AET → SortX → FillEE → Cover → Write } → Done(IRQ) → Idle`  
任意阶段错误 → `Error(IRQ+ERR) → Idle`。

## 建议切片（降低一次上板风险）

| 切片 | 内容 | 验收 |
|------|------|------|
| **P1a** | Master **读** outline + 仅 **LINE/MOVE/CLOSE/END**；建边；**1×** Odd/Even；写 A8（无 AA） | **DONE** — `VER=0x00010003`，`bad=0` 像素级 |
| **P1b** | 加入 **QUAD/CUBIC** Flatten + `FLAT_TOL` / `EDGE_OVF` | **DONE** — `VER=0x00010005`，depth≥3，`bad=0` |
| **P1c** | **4×/8× Coverage** + `OPA` | **DONE** — `VER=0x00010006`，4× soft-golden `bad=0` |
| **P1d** | 设计验收：单字形 CUBIC + AA | **DONE** — `PASS: font_vec P1 glyph A8`，`bad=0` |
| **P1e** | 自适应 `FLAT_TOL`（L∞ mid-chord） | **DONE** — `VER=0x00010007`，`bad=0` |

推荐先做 **P1a**（复用现有 Writer，扩展读通道与扫描）。

## RTL / 软件待办（草案）

1. **公共头文件**：`hw/font_vec_ip/font_vec_seg.h`（与 regs 并列）；Zephyr 模块 include。
2. **RTL**：拆模块或同文件演进 — `fetch` / `flatten` / `edge` / `scan_ee` / `coverage` / `writer`；顶层状态机替换纯色 fill FSM。
3. **Master**：启用 AR/R；读突发对齐 16 B；写路径继续合并 beat（可沿用 P0 打包逻辑写 α）。
4. **VER / ERR**：STATUS `[15:8]` 真正输出 `ERR_CODE`（P0 仅置了 ERR 位）。
5. **Zephyr probe**：构造静态 `font_vec_seg_t` 三角形（或预烘焙小字形）；flush outline；invd A8；与软件 golden（可用主机脚本生成）比对。
6. **bitstream**：BD 无新端口则只重综合；`psu_init` 刷新流程同 P0。
7. **文档**：更新 `BRINGUP.md` 中文记录 + 本文件状态。

## 风险（设计文档）

- 边数爆炸 → `FLAT_TOL` + max subdivision + `EDGE_OVF`。
- Odd/Even 与部分 TrueType NonZero 字形差异 → P1 接受；必要时字体预处理。
- Outline/DST 须 HI/LO + cache flush/invd（P0 已验证写侧；读侧同样要 flush outline）。
- 综合规模：边表 BRAM + 排序器可能抬高 LUT；P1a 可先限制 `MAX_EDGES`（如 256）与 `DST_W/H≤64`。

## 复现命令（开工后）

```powershell
cd C:\Users\EDY\Documents\openproj001\vg\vg_font\scripts
.\build_font_vec_bitstream.ps1
# 解包 XSA → xsa_tmp/psu_init.tcl 后：
.\jtag_flash_zephyr_with_bit.ps1
```

## 与仓库其它文档关系

- P0 计划译稿：[`docs/p0_axi_master_fill_计划.md`](p0_axi_master_fill_计划.md)
- 板上记录：[`../BRINGUP.md`](../BRINGUP.md) 文首「中文记录」
