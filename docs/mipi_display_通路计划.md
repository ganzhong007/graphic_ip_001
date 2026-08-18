# MIPI 显示通路（ATK-MPSoC P15）

> 日期：2026-08-17  
> 前置：Font Vector / WP3D 已写 DDR FB（`vg,ram-fb`）；物理屏此前未接

## 结论（硬件真相）

- 板载 **MIPI DSI**（26P FPC），**不是** Mini-DP 出图路径。
- ZU15EG **无 PS 硬核 DSI** → 必须走 **PL**：`DDR FB → VDMA/AXI-Stream → MIPI DSI TX → 屏`。
- 正点原子资料已有完整参考：`mipi_dsi_1.0` IP + 《FPGA 开发指南》第 22 章（彩条 / VDMA）。

## 引脚（官方表 22.5.1，BANK66）

| 信号 | 管脚 | 标准 |
|------|------|------|
| `mipi_dsi_rst_n` | AA3 | LVCMOS12 |
| `mipi_dsi_bl`（高=开背光） | AJ2 | LVCMOS12 |
| `mipi_dsi_clk_p/n` | U5 / pair | MIPI_DPHY_DCI |
| `mipi_dsi_data_p/n[0]` | AB8 | MIPI_DPHY_DCI |
| `mipi_dsi_data_p/n[1]` | AB6 | MIPI_DPHY_DCI |
| `mipi_dsi_data_p/n[2]` | Y10 | MIPI_DPHY_DCI |
| `mipi_dsi_data_p/n[3]` | V4 | MIPI_DPHY_DCI |
| 屏 ID（可选） | XADC VP U18 | ANALOG |

约束文件：[`vivado_font_vec/constrs/mipi_dsi_pins.xdc`](../vivado_font_vec/constrs/mipi_dsi_pins.xdc)

支持屏：正点原子 MIPI LCD（`MIPI_DSI_720P` / 1080P，靠 `LCD_ID` 电阻分压识别）。

## 仓库落点

| 路径 | 作用 |
|------|------|
| `hw/ip_repo/mipi_dsi_1.0/` | 从 ATK 抽出的 DSI TX IP |
| `vivado_font_vec/constrs/mipi_dsi_pins.xdc` | DSI 管脚约束 |

## 实施切片

| 步 | 目标 | 验收 |
|----|------|------|
| **M0** | 资料/引脚/IP 入库 | 本文档 + XDC + IP 目录 |
| **M1** | BD：clk_wiz + `mipi_dsi` + 彩条 | 板上彩条 |
| **M2** | AXI VDMA MM2S ← DDR FB | UART `PASS: mipi M2 vdma started` |
| **M3** | panel FB + WP3D blit | UART `PASS: mipi M3 fb on panel` |
| **M4** | WP3D 对齐屏 + 动画 | UART `PASS: mipi M4 wp3d on panel` |
| **M5** | font_vec 字形 + WP3D 同屏 | UART `PASS: mipi M5 font_vec+wp3d on panel` |
| **M6** | LVGL + `vg,ram-fb` → MIPI | UART `PASS: mipi M6 lvgl on panel` |
| **M7** | LVGL + WP3D 同屏 | UART `PASS: mipi M7 lvgl+wp3d on panel` |
| **M8** | 多字母「VG」+ WP3D | UART `PASS: mipi M8 text+wp3d on panel` |
| **M9** | 「Aura」4 字母 + WP3D | UART `PASS: mipi M9 aura+wp3d on panel` |
| **M10** | 中文「矢量」+ WP3D | UART `PASS: mipi M10 cjk+wp3d on panel` |
| **M11** | 双语 Aura + 矢量 + WP3D | UART `PASS: mipi M11 bilingual on panel` |
| **M12** | 产品展示 AuraCore + 矢量 + WP3D | UART `PASS: mipi M12 auracore on panel` ✅ |
| **M13** | SD/`BOOT.BIN` 脱机启动 M12 展示 | 上电无 JTAG → 同屏 + UART PASS |
| **M14** | WP3D 多 job 脑轮廓（参考 `brain_model_frame.png`） | UART `PASS: mipi M14 brain on panel` |

## 与现工程关系

```mermaid
flowchart LR
  WP3D[wp3d / font_vec] --> DDR[DDR FB]
  LVGL[LVGL / ram-fb] --> DDR
  DDR --> VDMA[AXI VDMA MM2S]
  VDMA --> AXIS[AXI-Stream RGB]
  AXIS --> DSI[mipi_dsi_1.0]
  DSI --> FPC[MIPI DSI FPC]
  FPC --> LCD[ATK MIPI LCD]
```

## 屏确认

用户确认：**720P**（720×1280）。

## 关键产物

| 项 | 路径 |
|----|------|
| 工作 bit | `vivado_font_vec/out/system_mipi_m2.bit` |
| 烧录（通用） | `scripts/jtag_flash_zephyr_with_bit.ps1` |
| M2 构建 | `scripts/build_mipi_m2_bitstream.tcl` |

## 注意

1. AArch64 访问 `0x80030000` 等 PL MMIO 须 `device_map()`。
2. Font Vector IP `MAX_DIM=64`：glyph box 超过 64 会被钳位（缺脚等问题）。
3. WP3D ATW 须置 `WP3D_CTRL_EN_ATW`，否则 yaw/pitch 无效。
4. `clk_wiz` `PRIM_IN_FREQ` 对齐 PS `pl_clk0`（**99.999001**）。

## M5 备注

glyph 画布须 ≤64；曾用 96×96 导致两脚被裁。

## M6–M7 备注

背景改为石板蓝 `#2A4A6E`（近黑底难辨）。M7 线框用顶点旋转 + `EN_ATW`。

## M10–M11 备注

NotoSansSC 子集：`zephyr_apps/mipi_m10_probe/src/notosans_sc_subset_ttf.*`（含 Aura 字母 +「矢量」）。

### M11 板上结果

```
eval hw=6 blend=6
wp nz=220
PASS: mipi M11 bilingual on panel
```

| 项 | 路径 |
|----|------|
| 探针 | `zephyr_apps/mipi_m11_probe` |
| ELF | `zephyr_atk_mpsoc_out/mipi_m11_probe_zephyr.elf` |
| 烧录 | `scripts/jtag_flash_mipi_m11.ps1` |

期望屏上：**Aura** 与 **矢量** 两行 + 下方转动线框。

**验收 PASS（用户确认可见）。**

## M12：AuraCore 展示（本切片）

同 bit：`AuraCore` + `矢量` + 下方旋转线框。

| 项 | 路径 |
|----|------|
| 探针 | `zephyr_apps/mipi_m12_probe` |
| ELF | `zephyr_atk_mpsoc_out/mipi_m12_probe_zephyr.elf` |
| 烧录 | `scripts/jtag_flash_mipi_m12.ps1` |

期望 UART：`PASS: mipi M12 auracore on panel`（`hw>=10`）；屏上 **AuraCore / 矢量** + 下方转动线框。

### M12 板上结果

```
eval hw=10 blend=10
mipi M12: wp nz=220
PASS: mipi M12 auracore on panel
```

**验收 PASS（用户确认可见 AuraCore / 矢量 + 转动线框）。**

## M13：SD / `BOOT.BIN` 脱机启动

把 M12 展示打成可 SD 启动镜像（无需 JTAG）。

| 项 | 路径 |
|----|------|
| BIF | `boot/auracore_mipi_m12.bif` |
| 打包 | `scripts/build_boot_bin_m12.ps1` |
| 产物 | `boot/out/BOOT.BIN` |

链：`PMUFW → FSBL → bit → BL31(EL3) → Zephyr M12(EL1)`。  
板子拨 **SD 启动**，FAT32 根目录放 `BOOT.BIN`，上电后 UART 期望同 M12 PASS。

说明：首版沿用仓库内 ATK `fsbl.elf`/`pmufw.elf`；若 PL MMIO 不通再从当前 XSA 重生 FSBL。

### M13 产物（已打包）

`boot/out/BOOT.BIN`（~28.1 MiB）。待用户拷到 SD（FAT32 根目录）并拨 SD 启动后板上验收。

## M14：WP3D 脑模型线框

参考 [`docs/assets/brain_model_frame.png`](assets/brain_model_frame.png)：水平轮廓环 + 线框立方体 + 底面网格 + 发光点。  
**不改 bitstream**：软件分批（每 job ≤16 顶点/边/粒子），MONO 绿，120×120 画布 6× 居中到 720×1280。

| 项 | 路径 |
|----|------|
| 探针 | `zephyr_apps/mipi_m14_brain_probe` |
| ELF | `zephyr_atk_mpsoc_out/mipi_m14_brain_probe_zephyr.elf` |
| 烧录 | `scripts/jtag_flash_mipi_m14.ps1` |

期望 UART：`PASS: mipi M14 brain on panel`（`edges>=80`、`nz>=400`）；屏上缓慢绕 Y 转动。

### M14 板上结果

```
WP3D ID=57503344 VER=00010008 canvas=120x120 batch=16
mipi M14: edges=168 nz=5259
PASS: mipi M14 brain on panel
```

