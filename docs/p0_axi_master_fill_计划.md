# P0 AXI-Master 图案填充（计划中文译稿）

> 原文：`C:\Users\EDY\.cursor\plans\p0_axi_master_fill_9de11769.plan.md`  
> 状态：下列待办在实施后均已完成。

---

**名称：** P0 AXI Master Fill  

**概述：** 按设计文档完成 P0：增加 32 位 AXI4 Master；在 `START` 时经 `S_AXI_HP0_FPD` 向 DDR 填充 `DST_W×DST_H` 的 A8 矩形，然后拉高 `DONE`/IRQ；随后重建 bitstream，并扩展 Zephyr probe 校验像素数据。

### 待办

| ID | 内容 | 状态 |
|----|------|------|
| rtl-master | 在 `font_vec_ip_p0` + `v1_0` 封装中加入 AXI4-Master A8 填充 FSM；`VER=0x00010001` | 已完成 |
| package-bd | 重新打包 IP；在 `build_font_vec_bitstream.tcl` 中将 `m_axi` 接到 `S_AXI_HP0_FPD`；重建 bit/XSA | 已完成 |
| zephyr-verify | 扩展 `font_vec_probe`：DDR 缓冲 + cache 操作 + 像素检查；用 TF-A 烧录 | 已完成 |
| docs | 更新 `BRINGUP.md`：master-fill PASS 与 HP0 映射 | 已完成 |

---

# P0 AXI-Master 图案填充

## 目标

用真实的 **DDR 写路径** 替换 P0 **定时器空转 stub**：

`START` → AXI-Master 向 `[DST_LO, DST_W×DST_H, STRIDE]` 写入纯色 A8 图案 → `STATUS.DONE` + IRQ。

通过判据（UART）：Zephyr 检查缓冲字节均等于 `COLOR[7:0]` 后打印 `PASS: font_vec P0 master fill`。

```mermaid
flowchart LR
  subgraph ps [PS A53 Zephyr]
    App[font_vec_probe]
    Buf[DDR A8 缓冲]
  end
  subgraph pl [PL]
    Lite[AXI-Lite 从机]
    M[AXI4 Master 32b]
    Core[填充 FSM]
  end
  App -->|MMIO 0x80010000| Lite --> Core
  Core --> M -->|S_AXI_HP0_FPD| Buf
  Core -->|pl_ps_irq0| App
```

## 约束（已锁定）

- **Master**：AXI4，**32 位**，与 Lite 共用同一 `pl_clk0` / `aresetn`（无 CDC）。
- **PS 端口**：使能并连接到 **`S_AXI_HP0_FPD`**（按设计文档）。
- **本切片格式**：**仅 A8**（`DST_CF=0`）；忽略 RGB565/ARGB。
- **几何**：行主序；地址 = `DST_LO + y*DST_STRIDE + x`；RTL 内将 `DST_W,DST_H` 钳位到 **≤64**，以限制运行时间与综合规模。
- **图案**：用 `COLOR[7:0]` 做纯色填充（写路径不使用 OPA）。
- **VER**：升至 `0x00010001`，便于软件识别具备 Master 能力的 IP。
- 保持 [`font_vec_regs.h`](hw/font_vec_ip/font_vec_regs.h) 中既有 Lite 映射与 IRQ 语义。

## RTL / IP

1. 扩展核心 [`hw/ip_repo/font_vec_ip_1.0/hdl/font_vec_ip_p0.v`](hw/ip_repo/font_vec_ip_1.0/hdl/font_vec_ip_p0.v)（同步副本在 `hw/font_vec_ip/`）：
   - 增加 `m_axi_*` 写通道端口（AW/W/B；AR 置空闲）。
   - 用写 FSM 替换 `FILL_CYCLES` 倒计时：`IDLE → ISSUE → WAIT_B → 下一像素/字 → DONE`。
   - 当 `addr[1:0]==0` 且本行剩余 ≥4 像素时，**每拍打包 4 个 A8 像素**；否则用单字节 `wstrb`。
   - 忙时若 `CTRL.ABORT`：尽量干净地放弃未完成 beat，置 `STATUS.ERR`。
2. 在 [`font_vec_ip_v1_0.v`](hw/ip_repo/font_vec_ip_1.0/hdl/font_vec_ip_v1_0.v) 中封装：引出 `m_axi` 及时钟/复位关联。
3. 更新 [`scripts/package_font_vec_ip.tcl`](scripts/package_font_vec_ip.tcl)：对 `m_axi` 与 `s_axi` 做 `ipx::associate_bus_interfaces`；更新描述/修订号。

## 块设计 / bitstream

更新 [`scripts/build_font_vec_bitstream.tcl`](scripts/build_font_vec_bitstream.tcl)：

- 不需要 `set_property CONFIG.PSU__USE__S_AXI_GP0 {0}`；使能 **`PSU__USE__S_AXI_HP0_FPD {1}`**（数据宽度 32，或由互联转换）。
- `create_bd_intf_net`：`font_vec_ip_0/m_axi` → `zynq_ultra_ps_e_0/S_AXI_HP0_FPD`（必要时自动插入互联）。
- HP0 FPD AXI 时钟来自 `pl_clk0`（或将 PS 的 `saxihp0_fpd_aclk` 接到 `pl_clk0`）。
- `assign_bd_address`，使 HP0 可访问 DDR（`0x00000000` 窗口）。
- Lite 仍映射在 **`0x80010000`**，IRQ 接 `pl_ps_irq0[0]`。
- 经 [`scripts/build_font_vec_bitstream.ps1`](scripts/build_font_vec_bitstream.ps1) 重建 → 刷新 `vivado_font_vec/out/*.bit`、`.xsa`，并解包 `psu_init.tcl`。

> **实施备注：** 本板 PS IP（Vivado 2020.2）上启用 HP0 的实际配置名为 **`PSU__USE__S_AXI_GP2 {1}`**（对应接口仍为 `S_AXI_HP0_FPD`，时钟脚为 `saxihp0_fpd_aclk`）。原文中的 `PSU__USE__S_AXI_HP0_FPD` 在该 IP 上不存在。

## Zephyr probe

1. 将期望的 `FONT_VEC_VER_P0` 检查改为 `0x00010001`（或同时接受旧值）。
2. 在 [`zephyr_apps/font_vec_probe/src/main.c`](zephyr_apps/font_vec_probe/src/main.c) 中：
   - 静态 `__aligned(64)` A8 缓冲（例如 32×32），初始化为 `0xA5`。
   - 物理地址用 `k_mem_phys_addr()`（本板恒等映射）；`START` 前 `sys_cache_data_flush_range`；`DONE` 后 `invd`。
   - 配置 `DST_*`、`COLOR=0x5A`、`DST_CF=A8`、`STRIDE=W`，调用 `font_vec_ip_run_irq`。
   - 校验全部字节 `== 0x5A`；打印 `PASS: font_vec P0 master fill`。
3. 保持 TF-A 烧录路径（[`jtag_flash_zephyr_with_bit.ps1`](scripts/jtag_flash_zephyr_with_bit.ps1) + `bl31.elf`）。

## 文档

更新 [`BRINGUP.md`](BRINGUP.md)：`VER 0x00010001`、HP0 连接、填充语义、新 PASS 字符串、重建/烧录命令。

## 风险说明

- HP0 时钟/复位关联是常见 Vivado 坑——脚本必须正确设置 `saxihp0_fpd_aclk`。
- 带 cache 的 A8 缓冲若不做 invd 会假失败；probe 必须做 cache 操作。
- 首版以单拍 / 短突发为主；足以证明 Master→DDR，再进入 P1 Flatten。
