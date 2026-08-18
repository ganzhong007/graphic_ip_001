# Font Vector / AuraCore — ATK-MPSoC (ZU15EG) Bring-up

## PS 与 PL（芯片分工）

本工程跑在 **Zynq UltraScale+（ZU15EG）** 上。芯片内分两块：

| 缩写 | 全称 | 是什么 |
|------|------|--------|
| **PS** | Processing System | **硬核处理器系统**：Cortex-A53、R5、DDR 控制器、UART、GIC、时钟/复位等。Zephyr / LVGL / 驱动跑在这里。 |
| **PL** | Programmable Logic | **可编程逻辑（FPGA）**：bitstream 里的 `font_vec_ip`、`wp3d_render_ip`、MIPI DSI、VDMA 等硬件加速与外设。 |

关系：

- **PS** = CPU / OS 侧：准备顶点、字体 outline、写 AXI-Lite 寄存器、处理 IRQ  
- **PL** = 硬件加速侧：光栅化字形、画线框/粒子、经 VDMA 出 MIPI  
- 两边用 **AXI**（font_vec `0x80010000`、WP3D `0x80020000`、VDMA `0x80030000`）和 **IRQ**（`pl_ps_irq0` → GIC）通信  

「下 bit / 烧 bitstream」是给 **PL** 编程；串口里看到的 Zephyr 跑在 **PS** 的 A53 上。AArch64 访问 PL MMIO 须经驱动 `device_map()` / `DEVICE_MMIO_MAP`，否则会 data abort。

```mermaid
flowchart LR
  PS[PS: A53 + Zephyr] -->|AXI-Lite / IRQ| PL[PL: font_vec + WP3D + VDMA + DSI]
  PL -->|AXI Master 写| DDR[DDR FB]
  PS -->|读/组帧| DDR
  PL --> MIPI[MIPI 屏]
```

WP3D / AuraCore 设计说明见 [`docs/wp3d_auracore_设计.md`](docs/wp3d_auracore_设计.md)（含同节展开）。

---

## 中文记录（P0 AXI-Master 图案填充）

### 结论

在正点原子 **ATK-MPSoC P15**（`xczu15eg-ffvb1156-2-i`）上，P0 已从「定时器空转」升级为真实 **DDR 写路径**，板上 UART 验证通过：

```
ID=46564543 VER=00010001 STATUS=00000000 irqn=121
dst_pa=00018000 buf=0x18000 w=32 h=32 color=5a
font_vec: IRQ ok irq_count=1 STATUS=00000002
irq ret=0 STATUS=00000002 PERF=6404
PASS: font_vec P0 master fill
```

行为：`CTRL.START` → AXI4 Master 按 `DST_LO / W×H / STRIDE` 向 DDR 写纯色 A8（`COLOR[7:0]`）→ `STATUS.DONE` + IRQ。

### 硬件与工具

| 项 | 值 |
|----|-----|
| 板卡 / 器件 | ATK-MPSoC P15 / `xczu15eg-ffvb1156-2-i` |
| JTAG | Digilent HS1 |
| UART | **COM3 @ 115200**（CH340） |
| 工具链 | Vivado/Vitis **2020.2**，Zephyr `zynqmp_apu`，SDK `C:\Users\EDY\zephyr-sdk-1.0.1` |
| 启动链 | PMUFW → FSBL → bit → 完整 `psu_init` → Zephyr → **TF-A bl31** |

### 地址与连接

| 项 | 值 |
|----|-----|
| Lite 从机 | `M_AXI_HPM0_LPD`，基址 **`0x80010000`**（64 KB） |
| Master | `font_vec_ip/m_axi` → **`S_AXI_HP0_FPD`**（PS 配置项名：`PSU__USE__S_AXI_GP2=1`） |
| Master 可达 DDR | HP0_DDR_LOW `@ 0x00000000`（2 GB） |
| HP0 时钟 | `saxihp0_fpd_aclk` 接 `pl_clk0`（同源，无 CDC） |
| IRQ | `pl_ps_irq0[0]` → GIC SPI **89** → IRQ ID **121** |
| ID / VER | `FVEC` / **`0x00010001`**（Master 能力标志） |

填充约束：仅 A8；行主序；W/H RTL 钳位 ≤64；对齐且同行剩余 ≥4 时每拍写 4 像素，否则单字节 `wstrb`。

### 已改文件（要点）

- RTL：`hw/ip_repo/font_vec_ip_1.0/hdl/font_vec_ip_p0.v`、`font_vec_ip_v1_0.v`（同步 `hw/font_vec_ip/`）
- 打包 / BD：`scripts/package_font_vec_ip.tcl`、`scripts/build_font_vec_bitstream.tcl`
- 寄存器：`hw/font_vec_ip/font_vec_regs.h`（VER→`0x00010001`）
- Zephyr：驱动写全量 job 寄存器；`zephyr_apps/font_vec_probe` 用 32×32 A8 缓冲 + cache flush/invd + 像素校验
- 产物：`vivado_font_vec/out/font_vec_system_wrapper.{bit,xsa}`，`zephyr_atk_mpsoc_out/font_vec_probe_zephyr.elf` + `bl31.elf`

### 复现命令

```powershell
# 重新打包 IP + 出 bit/XSA
cd C:\Users\EDY\Documents\openproj001\vg\vg_font\scripts
.\build_font_vec_bitstream.ps1
# 解包 XSA 刷新 xsa_tmp/psu_init.tcl 后：
.\jtag_flash_zephyr_with_bit.ps1
```

### 关键经验（勿再踩）

1. 新 bit/XSA 后必须跑 **完整 `psu_init`**，否则 Lite 只有 `+0`（ID）可读。  
2. 无 TF-A 时 tick/IRQ 异常；板上验证须带 **`bl31.elf`**。  
3. 缓存缓冲：START 前 `flush`，DONE 后 `invd`，否则像素比对会假失败。  
4. 启用 HP0 的 PS 参数是 **`PSU__USE__S_AXI_GP2`**，时钟脚名为 **`saxihp0_fpd_aclk`**（不是文档里偶尔写的 `PSU__USE__S_AXI_HP0_FPD`）。

### 相对上一阶段

此前已证明：Lite MMIO、`ID/VER/OPA`、定时器 stub 的 poll+IRQ（`PASS: font_vec P0 alive (poll+IRQ)`，`VER=00010000`）。本阶段用 Master→HP0→DDR 实写替代 stub。

计划原文中文译稿见：[`docs/p0_axi_master_fill_计划.md`](docs/p0_axi_master_fill_计划.md)。  
下一阶段（P1）实施计划见：[`docs/p1_flatten_计划.md`](docs/p1_flatten_计划.md)。  
P1a 时序/像素级专项记录：[`docs/p1a_timing_像素级记录.md`](docs/p1a_timing_像素级记录.md)。

### P1a 验证（2026-08-16）

```
ID=46564543 VER=00010003
filled hw=256 golden=256 bad=0
PASS: font_vec P1a LINE raster
```

能力：Master 读 `font_vec_seg_t` → MOVE/LINE/CLOSE 建边 → Odd/Even → 写 A8；`SEG_COUNT==0` 时仍走 P0 纯色填充。  
曾因 100 MHz 单周期 32 位÷（WNS≈-20 ns）导致右缘拖尾；已改为垂直快路径 + 多周期求交（WNS≈+5.1 ns），像素级 soft-golden 对齐。PNG：`vivado_font_vec/out/p1a_render_hw_x16.png`。

### P1b 验证（2026-08-16）

```
ID=46564543 VER=00010005
filled hw=188 golden=188 bad=0
PASS: font_vec P1b QUAD flatten
```

`ST_FLAT`：QUAD/CUBIC De Casteljau 栈，固定 **depth≥3** 出边（与 soft 一致）；时序 met。PNG：`vivado_font_vec/out/p1b_render_hw_x16.png`。  
见 [`docs/p1b_flatten_计划.md`](docs/p1b_flatten_计划.md)。

### P1c 验证（2026-08-16）

```
ID=46564543 VER=00010006
nonzero hw=196 golden=196 bad=0
PASS: font_vec P1c coverage AA
```

边端点 **Q8.8**；`AA_MODE=4×` 子采样累加 `cover[]` 再写可变 α；路由后 WNS≈+4.5 ns。PNG：`vivado_font_vec/out/p1c_render_hw_x16.png`。  
见 [`docs/p1c_coverage_计划.md`](docs/p1c_coverage_计划.md)。

### P1 glyph 验收（2026-08-16）

```
ID=46564543 VER=00010006
nonzero hw=282 golden=282 bad=0
PASS: font_vec P1 glyph A8
```

风格化 “D”（LINE + **CUBIC**）+ AA 4×；IP 仍为 P1c。PNG：`vivado_font_vec/out/p1_glyph_render_hw_x16.png`。  
见 [`docs/p1d_glyph_计划.md`](docs/p1d_glyph_计划.md)。

### P1e 验证（2026-08-16）

```
ID=46564543 VER=00010007
nonzero hw=286 golden=286 bad=0
PASS: font_vec P1e adaptive flat
```

`FLAT_TOL` L∞ 中点弦自适应细分（硬上限 depth=5）；路由后 WNS≈+2.2 ns。PNG：`vivado_font_vec/out/p1e_render_hw_x16.png`。  
见 [`docs/p1e_adaptive_flat_计划.md`](docs/p1e_adaptive_flat_计划.md)。

### P2a 验证（2026-08-16）

```
ID=46564543 VER=00010007
a8 nonzero hw=286 golden=286 bad=0
rgb565 bad=0 fg=f800
PASS: font_vec P2 draw_buf blend
```

`font_vec_draw_a8` + CPU 软混 RGB565（设计「先软混到 C」）；IP 仍为 P1e。PNG：`vivado_font_vec/out/p2_render_hw_x16.png`。  
见 [`docs/p2_draw_buf_计划.md`](docs/p2_draw_buf_计划.md)。

### P2b 验证（2026-08-16）

```
ID=46564543 VER=00010007
a8 bad=0 rgb565 bad=0
PASS: font_vec P2b vfont unit
```

`evaluate_cb`/`dispatch_cb` 同形 draw-unit（LETTER→IP A8→软混）；真 LVGL 模块因 GitHub 不可达未拉取。  
见 [`docs/p2b_vfont_unit_计划.md`](docs/p2b_vfont_unit_计划.md)。

### P2c 验证（2026-08-16）

```
VER=00010007 any_eval=14 a8/rgb bad=0
PASS: font_vec P2c lvgl unit
```

真 LVGL（`bbedf265`）+ `dummy-dc` 64×64 + `lv_draw_create_unit` 挂接；IP 字形路径仍 pixel-pass。  
见 [`docs/p2c_lvgl_unit_计划.md`](docs/p2c_lvgl_unit_计划.md)。

### P2d：FT outline → IP

烘焙 NotoSansSC ‘A’（LVGL `test_freetype_outline.c`）→ `font_vec_ft_outline` → IP AA4×。  
见 [`docs/p2d_ft_outline_计划.md`](docs/p2d_ft_outline_计划.md)。

```
ft outline A segs=21
a8 nonzero hw=224 golden=224 bad=0
rgb565 bad=0
PASS: font_vec P2d ft outline IP
```

### P2e：FreeType LETTER

真 FreeType + MEMFS Roboto + `vfont_hw` 认领 VECTOR；见 [`docs/p2e_freetype_letter_计划.md`](docs/p2e_freetype_letter_计划.md)。

```
letter_eval=7 hw_letter=7 a8/rgb bad=0
PASS: font_vec P2e freetype LETTER
```

### P2f：layer blend + RAM FB

`metrics` 缩放定位 → IP A8 → `lv_draw_sw_blend` 进 LVGL layer；`vg,ram-fb` 替换 `dummy-dc`。  
见 [`docs/p2f_layer_blend_fb_计划.md`](docs/p2f_layer_blend_fb_计划.md)。物理 Mini-DP 需后续开 PS DP。

```
eval letter=1 any=2 hw=1 blend=1
fb nonzero=210 redish=210
PASS: font_vec P2f layer blend FB
```

---

## Verdict

P0 **AXI-Master A8 fill** is proven on ATK-MPSoC P15 / `xczu15eg-ffvb1156-2-i`:

```
ID=46564543 VER=00010001 …
PASS: font_vec P0 master fill
```

Earlier Lite-only bring-up (timer stub, `VER=00010000`) remains documented below as the MMIO/IRQ baseline.

Hardware: Digilent JTAG-HS1 + UART **COM3 @ 115200** (CH340).  
Tools: Vivado/Vitis **2020.2**, Zephyr `zynqmp_apu`, SDK `C:\Users\EDY\zephyr-sdk-1.0.1`.

---

## Address map

| Item | Value |
|------|-------|
| Part | `xczu15eg-ffvb1156-2-i` |
| Lite AXI | `M_AXI_HPM0_LPD` (PS aperture **`0x80000000` + 512 MB**) |
| IP base | **`0x80010000`** (64 KB) |
| Master AXI | `font_vec_ip/m_axi` → **`S_AXI_HP0_FPD`** (PS config `PSU__USE__S_AXI_GP2=1`) |
| Master DDR | HP0_DDR_LOW `@ 0x00000000` (2 GB) |
| HP0 clock | `saxihp0_fpd_aclk` tied to `pl_clk0` |
| IRQ | `pl_ps_irq0[0]` → GIC SPI **89** → IRQ ID **121** |
| Clock / reset | `pl_clk0` ~100 MHz / `rst_ps8_0_99M/peripheral_aresetn` |
| ID | `0x46564543` (`FVEC`) |
| VER (P0 master) | **`0x00010001`** |

Register map: `hw/font_vec_ip/font_vec_regs.h`.

Fill semantics (P0): `CTRL.START` → AXI master writes solid A8 (`COLOR[7:0]`) into `[DST_LO, DST_W×DST_H, STRIDE]` (W/H clamped ≤64) → `STATUS.DONE` + IRQ if `IRQ_EN`.

Why not Lite `@0x80000000`? HPM0_LPD window starts there; using `0x80010000` avoids the first page where DDR-high / decode quirks were confusing debug. Valid range for this master is still `0x80000000`–`0x9FFFFFFF`.

---

## Critical lesson: full `psu_init` after bitstream

### Symptom

Baremetal / XSDB reads:

- `base+0` (ID) → correct `FVEC`
- `base+4` / writes / STATUS / PERF → always `0`
- Probe still finished (`MARK=A5A5A5A5`) — not a CPU hang

ARADDR-echo RTL proved **offset ≠ 0 never reached the slave’s RDATA path** when only isolation removal ran.

### Cause

Stock ATK `fsbl.elf` + only:

```tcl
psu_ps_pl_reset_config
psu_ps_pl_isolation_removal
```

is **not** enough after programming a **new** bit/XSA.  
Full **`psu_init`** (from that XSA’s `psu_init.tcl`) programs PS apertures so the whole IP window is reachable.

### Required order (JTAG)

1. PMUFW → FSBL  
2. `fpga -f …bit` (target **`PL`**)  
3. `source psu_init.tcl` → **`psu_init`** → `psu_ps_pl_reset_config` → `psu_ps_pl_isolation_removal`  
4. Load / run A53 software  

Scripts already updated: `jtag_verify_font_vec.tcl`, `jtag_flash_zephyr_with_bit.tcl`.

---

## Artifacts

| Path | Role |
|------|------|
| `hw/font_vec_ip/font_vec_regs.h` | Shared reg map |
| `hw/font_vec_ip/font_vec_ip_p0.v` | RTL (Lite + AXI4 Master A8 fill + IRQ) |
| `hw/ip_repo/font_vec_ip_1.0/` | Packaged IP `vg.com:user:font_vec_ip:1.0` |
| `vivado_font_vec/out/font_vec_system_wrapper.bit` | Bitstream |
| `vivado_font_vec/out/font_vec_system_wrapper.xsa` | HW platform |
| `vivado_font_vec/out/xsa_tmp/psu_init.tcl` | **Must** use after `fpga` |
| `boot/fsbl.elf`, `boot/pmufw.elf` | ATK boot ELFs |
| `zephyr_atk_mpsoc_out/font_vec_probe_asm.elf` | Baremetal MMIO probe |
| `zephyr_atk_mpsoc_out/font_vec_probe_zephyr.elf` | Zephyr app + driver |
| `zephyr_atk_mpsoc_out/bl31.elf` | TF-A BL31 (required for tick/IRQ) |
| `zephyr/` | Out-of-tree module + `vg,font-vec-ip` driver |

---

## Repeatable commands

### Rebuild bitstream

```powershell
cd C:\Users\EDY\Documents\openproj001\vg\vg_font\scripts
.\build_font_vec_bitstream.ps1
```

BD flow: ATK `7_custom_ip` → replace `breath_led` with `font_vec_ip` → Lite `@ 0x80010000` / 64K → enable HP0 (`PSU__USE__S_AXI_GP2`) → `m_axi`→`S_AXI_HP0_FPD` → synth/impl.

### MMIO verify (no Zephyr)

```powershell
& 'C:\Xilinx\Vitis\2020.2\bin\xsdb.bat' `
  'C:\Users\EDY\Documents\openproj001\vg\vg_font\scripts\jtag_verify_font_vec.tcl'
```

Expect: `PASS: FVEC ID/VER/OPA/START/DONE/PERF/MARK OK` (Lite path; master fill needs Zephyr buffer check).

### Rebuild baremetal probe

```powershell
$tc = 'C:\Users\EDY\zephyr-sdk-1.0.1\gnu\aarch64-zephyr-elf\bin'
$dir = 'C:\Users\EDY\Documents\openproj001\vg\vg_font\zephyr_apps\font_vec_probe_asm'
$out = 'C:\Users\EDY\Documents\openproj001\vg\vg_font\zephyr_atk_mpsoc_out'
& "$tc\aarch64-zephyr-elf-gcc.exe" -nostdlib "-T$dir\probe.ld" `
  -o "$out\font_vec_probe_asm.elf" "$dir\probe.S"
```

### Rebuild Zephyr probe

```powershell
cd C:\Users\EDY\Documents\openproj001\vg\zephyrproject
$env:ZEPHYR_BASE = "$pwd\zephyr"
$env:ZEPHYR_SDK_INSTALL_DIR = 'C:\Users\EDY\zephyr-sdk-1.0.1'
$env:ZEPHYR_TOOLCHAIN_VARIANT = 'zephyr'
# Keep Xilinx dtc off PATH if configure fails
# GNU make required (e.g. tools/w64devkit/.../bin)
west build -b zynqmp_apu -d build_font_vec_probe `
  C:/Users/EDY/Documents/openproj001/vg/vg_font/zephyr_apps/font_vec_probe -- `
  -DCONFIG_BUILD_WITH_TFA=n `
  -DZEPHYR_EXTRA_MODULES=C:/Users/EDY/Documents/openproj001/vg/vg_font/zephyr
Copy-Item -Force build_font_vec_probe\zephyr\zephyr.elf `
  C:\Users\EDY\Documents\openproj001\vg\vg_font\zephyr_atk_mpsoc_out\font_vec_probe_zephyr.elf
```

DT overlay: `zephyr_apps/font_vec_probe/boards/zynqmp_apu.overlay` (`@80010000`).

### Zephyr + bitstream (JTAG)

```powershell
cd C:\Users\EDY\Documents\openproj001\vg\vg_font\scripts
.\jtag_flash_zephyr_with_bit.ps1 `
  -ZephyrElf '..\zephyr_atk_mpsoc_out\font_vec_probe_zephyr.elf'
```

UART expect: `PASS: font_vec P0 master fill` after IRQ fill + cache invalidate + pixel check (`COLOR=0x5A`).

---

## RTL / AXI notes

- Slave follows Xilinx AXI4-Lite pattern: **latch AW/AR address on accept**, decode with `addr[7:2]` (word index).
- `C_S_AXI_ADDR_WIDTH = 16` matches 64 KB range.
- Master is AXI4 **32-bit**, same `pl_clk0` / `aresetn` as Lite (no CDC).
- P0 fill packs **4 A8 pixels/beat** when `addr[1:0]==0` and ≥4 pixels remain on the row; else single-byte `wstrb`.
- `CTRL.ABORT` while busy completes the outstanding beat then sets `STATUS.ERR`.

### Debug dead-ends (do not re-litigate without new evidence)

| Hypothesis | Result |
|------------|--------|
| Broken AXI FSM only | ID repeated OK; still only +0 until `psu_init` |
| D-cache line fill | SCTLR already `C=0`; not the cause |
| Wrong IP base only | Same +0-only bug at `0x80010000` until full `psu_init` |
| XSDB `mrd` blocked on PL | Use A53 + `memmap`, or run after full `psu_init` |
| Cached A8 buffer without invd | Zephyr false-fail; probe must flush before START and invd after DONE |

---

## Zephyr integration

- Module: `zephyr/` (`compatible = "vg,font-vec-ip"`).
- Driver: `zephyr/drivers/misc/font_vec_ip/font_vec_ip.c`
- App: `zephyr_apps/font_vec_probe` (overlay `@80010000`, SPI **89**).

### MMU / MMIO (fixed)

With MMU on, raw `sys_read32(0x80010000)` **data-aborts** (`FAR=0x80010000`, empty L1 PTE).  
Driver uses `DEVICE_MMIO_ROM` / `DEVICE_MMIO_RAM` / `DEVICE_MMIO_MAP(..., K_MEM_CACHE_NONE)` / `DEVICE_MMIO_GET`.

### Zephyr Lite baseline (TF-A, timer stub)

```
NOTICE:  BL31: Secure code at 0x60000000
*** Booting Zephyr OS build 4.4.99 ***
*** font_vec probe (TF-A) ***
--- tick check ---
sleep ok
ID=46564543 STATUS=00000000 irqn=121
poll ret=0 STATUS=00000002 PERF=17
font_vec: IRQ ok irq_count=1 STATUS=00000002
PASS: font_vec P0 alive (poll+IRQ)
```

### Zephyr master-fill (verified with TF-A)

```
NOTICE:  BL31: Secure code at 0x60000000
*** Booting Zephyr OS build 4.4.99 ***
*** font_vec probe (P0 master fill + TF-A) ***
--- tick check ---
sleep ok
ID=46564543 VER=00010001 STATUS=00000000 irqn=121
dst_pa=00018000 buf=0x18000 w=32 h=32 color=5a
font_vec: IRQ ok irq_count=1 STATUS=00000002
irq ret=0 STATUS=00000002 PERF=6404
PASS: font_vec P0 master fill
```

Boot: PMUFW → FSBL → bit → full `psu_init` → Zephyr ELF → **`bl31.elf`** → `con`.

Artifacts: `zephyr_atk_mpsoc_out/font_vec_probe_zephyr.elf`, `zephyr_atk_mpsoc_out/bl31.elf`.  
Flash: `scripts/jtag_flash_zephyr_with_bit.ps1` (auto-loads `bl31` if present).

Build needs GNU `make` on PATH (portable copy under `tools/w64devkit/.../bin`) and `CONFIG_BUILD_WITH_TFA=y`.

### IRQ / tick root cause (resolved)

Without TF-A: `CNTPCT` ran but arch-timer PPI / GIC NS path were wrong → `k_msleep` hung and PL SPI 121 never reached the ISR.  
With TF-A: tick works; `irq_count=1` on `START|IRQ_EN`.

---

## Hardware / license

- Board: 正点原子 ATK-MPSoC P15, `chipid=zu15eg`.
- License: Enterprise eval OK for ZU15EG synth (path via `XILINXD_LICENSE_FILE`).
- If synth fails with “no license for xczu15eg”, fix license before rebuild.

---

## Next steps

1. ~~Zephyr / TF-A / PL IRQ / P0–P2f（layer blend + RAM FB）~~ **DONE**.  
2. ~~WP3D D0–D4~~ **DONE**（见 [`docs/wp3d_auracore_设计.md`](docs/wp3d_auracore_设计.md)）。  
3. ~~MIPI 显示通路 M0–M12~~ **DONE**（彩条→VDMA→LVGL→AuraCore 屏上展示；见 [`docs/mipi_display_通路计划.md`](docs/mipi_display_通路计划.md)）。  
4. **M13**：SD/`BOOT.BIN` 脱机启动 M12（`scripts/build_boot_bin_m12.ps1` → `boot/out/BOOT.BIN`）。  
5. **M14**：WP3D 多 job 脑轮廓（`zephyr_apps/mipi_m14_brain_probe`，见设计 §3.2.1）。
