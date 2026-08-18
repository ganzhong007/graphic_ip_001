# AuraCore / WP3D Render IP — 设计说明书（合并稿）

> **权威文档**（替代原分册：命名、并重、优势细化、寄存器图、微架构、Particle、D0–D4 计划）  
> 日期：2026-08-17  
> 对齐代码：`VER = 0x00010008`（D4a）、RTL `hw/wp3d_render_ip/wp3d_render_ip_d0.v`、头文件 `wp3d_regs.h` / `wp3d_types.h`  
> 板上：ATK-MPSoC P15 / `xczu15eg`，基址 **`0x80020000`**

本文区分两类内容：

| 标记 | 含义 |
|------|------|
| **【已实现】** | FPGA RTL + Zephyr 探针已板上 PASS |
| **【目标/ASIC】** | 产品叙事与后续硅片目标；原型未完整落地 |

---

## 1. PS 与 PL（芯片分工）

本工程跑在 **Zynq UltraScale+（ZU15EG）** 上。芯片内分两块：

| 缩写 | 全称 | 是什么 |
|------|------|--------|
| **PS** | Processing System | **硬核处理器系统**：Cortex-A53、R5、DDR 控制器、UART、GIC、时钟/复位等。Zephyr / LVGL / 驱动跑在这里。 |
| **PL** | Programmable Logic | **可编程逻辑（FPGA）**：bitstream 里的 `font_vec_ip`、`wp3d_render_ip`、MIPI DSI、VDMA 等硬件加速与外设。 |

关系：

- **PS** = CPU / OS 侧：准备顶点、字体 outline、写 AXI-Lite 寄存器、处理 IRQ  
- **PL** = 硬件加速侧：光栅化字形、画线框/粒子、经 VDMA 出 MIPI  
- 两边用 **AXI**（如 font_vec `0x80010000`、WP3D `0x80020000`、VDMA `0x80030000`）和 **IRQ**（`pl_ps_irq0` → GIC）通信  

「下 bit / 烧 bitstream」是给 **PL** 编程；串口里看到的 Zephyr 跑在 **PS** 的 A53 上。AArch64 访问 PL MMIO 须经驱动 `device_map()`，否则会 data abort。

```mermaid
flowchart LR
  PS[PS: A53 + Zephyr] -->|AXI-Lite / IRQ| PL[PL: font_vec + WP3D + VDMA + DSI]
  PL -->|AXI Master 写| DDR[DDR FB]
  PS -->|读/组帧| DDR
  PL --> MIPI[MIPI 屏]
```

---

## 2. 命名与定位

| 用途 | 名称 |
|------|------|
| 产品名 | **AuraCore**（亦称 AuraCore GPU） |
| IP 全称 | **WP3D Render IP**（Wireframe & Particle 3D） |
| Vivado IP | `wp3d_render_ip` `1.0` |
| 短 ID / 魔术字 | `WP3D` = `0x57503344` |
| Zephyr compatible | `vg,wp3d-render-ip` |
| 驱动前缀 | `wp3d_` |
| 源码 | `hw/wp3d_render_ip/`、`zephyr/drivers/misc/wp3d_render_ip/` |

曾用名（废弃）：`WireframePartical` / `WireframeParticalRenderIP`。

**定位：** 专属 PL 固定功能渲染核，**Wireframe ⊕ Particle 并重**；与 `font_vec_ip`（矢量字体）并列，分址、分 IRQ。

**非目标（首版/当前 FPGA）：** 实体填充、全局光照、通用 GPU、IEEE-754 物理、完整 SPH 粒子。

---

## 3. 板上落点（与代码一致）

| 项 | 值 |
|----|-----|
| Lite 基址 | `0x80020000`（64 KB） |
| IRQ | `pl_ps_irq0[1]` → GIC SPI **90** → IRQ ID **122** |
| font_vec（并列） | `0x80010000`，SPI **89** / ID **121** |
| AXI Master | 读顶点/边/粒子；写 ARGB8888（或其它 `DST_CF`）DDR FB |
| 时钟 | `pl_clk0` ≈ 100 MHz（FPGA 原型单钟） |
| 当前 VER | **`0x00010008`**（D4a） |
| 片上缓存上限 | `MAX_V=16` / `MAX_E=16` / `MAX_P=16`（RTL 参数；见 §3.1） |

工作 bitstream（含 MIPI）：`vivado_font_vec/out/system_mipi_m2.bit`  
探针：`zephyr_apps/wp3d_probe` → `PASS: wp3d D4 token+atw`  
屏上展示：MIPI M3–M12（见 [`mipi_display_通路计划.md`](mipi_display_通路计划.md)）

### 3.1 为何每帧约 16 顶点 / 边 / 粒子？

**不是** ZU15EG 片子「只能画 16 条线」，而是 **当前 RTL 的 bring-up 参数**。

实现方式（`wp3d_render_ip_d0.v`）：

1. 模块参数默认 `MAX_V = MAX_E = MAX_P = 16`  
2. `START` 后 AXI Master **整表读入**片上数组，例如：
   - `vtx_x/y/z[0:MAX_V-1]`
   - `edge_i/j[0:MAX_E-1]`
   - `prt_*[0:MAX_P-1]`  
3. 光栅阶段只遍历这些数组；`VTX_COUNT` / `EDGE_COUNT` / `PRT_*` 超过上限会被 **钳到 MAX_***  

选择 16 的原因（工程取舍）：

| 原因 | 说明 |
|------|------|
| 验证优先 | D0–D4a 先打通 MMIO、DDR 读写、双通道、Glow、ATW，用小场景验收 |
| 资源/时序 | 数组综合进 LUT/寄存器或小 BRAM；索引宽度现为 5-bit 量级，改大要连带改状态机 |
| 非流式架构 | 一帧「先全部装载再画」，不是边读边画；MAX 直接等于本帧几何容量 |
| 可改 | 加大 `MAX_*` 重综合，或改成 **流式**（不落全表）才能逼近脑模型那种密线框 |

产品叙事里的「千级边 / 8k 粒子」属于 **【目标】**，当前板上未实现。

### 3.1.1 720p 单色屏：`MAX_*` 该改多大？

设计书单色 @120 Hz 配额（见 §5.3）：≤**417 段/帧**、≤**4k 点/帧**。分辨率 720×1280 主要约束画线像素吞吐，**不**要求 `MAX_* = W×H`。

| 参数 | 单色产品建议 | 说明 |
|------|--------------|------|
| `MAX_E` | **512**（下限对齐 417） | 取 2ⁿ 便于索引 |
| `MAX_V` | **512～1024** | 轮廓共享顶点 ≈E；少共享取大 |
| `MAX_P` | **4096** | 单色粒子标称 |

**不能只改三行 parameter：** 当前 `load_idx` / `wire_idx` / `prt_idx` 为 **`[4:0]`**（有效 ≤32），`EDGE_DIRTY` / `PRT_SLAB_MASK0` 亦为 32-bit。

| 台阶 | 值 | 前提 |
|------|-----|------|
| 现架构只改参数 | `MAX_*=32` | 不改位宽的上限 |
| 单色脑模型 demo | E=512，V=512，P=4096 | 加宽索引（约 9～12 bit）+ BRAM + 脏边/slab 扩展 |
| 更密轮廓 | 流式边读边画 + LOD | 不宜无限加大片上全表 |

---

## 3.2 参考画面分析：脑模型 demo（2026-08-17）

源文件：[`docs/assets/brain_model_3.3s-4.2s.mp4`](assets/brain_model_3.3s-4.2s.mp4)（H.264）；抽帧：[`docs/assets/brain_model_frame.png`](assets/brain_model_frame.png)。

| 观察 | 结论 |
|------|------|
| 脑形 | **水平轮廓线 / 切片线**叠成体积感，线间透空，可见背面线 |
| 填面 | **无**不透明三角面 / 皮层填色 |
| 外框 | 白色 **线框立方体** + 底面网格 |
| 点缀 | 黄/白 **发光点**（粒子语义） |
| 风格归类 | **纯线框 + 点**，无实心填面 |

与 WP3D：

- **路线匹配**：Wireframe ⊕ Particle 正是该观感  
- **当前差距**：密轮廓 + 立方体网格远超单 job 16 边；加大 `MAX_*` 或流式才能一次装完  

### 3.2.1 M14 软件实现（现 IP，不改 bit）

`zephyr_apps/mipi_m14_brain_probe`：解析几何 → 多 `START` 合成同一 120×120 FB。

| 层 | 做法 |
|----|------|
| 脑 | 16 层水平环 × 12 段（双半球 cleft + 褶皱），每环 1 job，Glow=1 |
| 盒 | 8 顶点 / 12 边，1 job |
| 网格 | 5+5 底边，2 job |
| 点 | 16 粒子贴在轮廓上，1 job |
| 投影 | 软件 yaw + 斜等轴；Q8.8 屏坐标 2..117 |
| 出屏 | 6× 居中 blit → 720×1280；`MONO_4BIT` 绿 HUD |
| 验收 | `PASS: mipi M14 brain on panel` |

约束：RTL 仍 `MAX_*=16`；更密/白盒线需改色 LUT 或加宽索引。

逐帧审计（钳位网格过长、无 Z 遮挡错误）见 [`assets/m14_brain_frame_audit.md`](assets/m14_brain_frame_audit.md)。软件侧已：缩小立方体、线段裁剪、远/近盒棱分两次画。  

---

## 4. 并重宪法（设计原则）

| 原则 | 含义 |
|------|------|
| **对等 SLA** | 任一通道不得独占帧窗；各有硬配额 |
| **对等能效** | 以 nJ/可见像素（或代理：`pix_writes`）考核，禁止「只保线框」 |
| **对等 ISA** | Wire / Particle 同级；寄存器位域触发，无主从 |
| **共享后端** | 姿态原点/ATW 偏移、Z→色、Glow、FB 写出共享 |
| **分离前端** | 边列表 vs 粒子数组；令牌交错发放写端口 |

**禁止：** 「粒子用线框剩余时间」、线框优先合成、通道关闭后仍占用另一侧配额。

```mermaid
flowchart TB
  SoC[SoC / Zephyr] --> Lite[AXI-Lite 配置]
  Lite --> FEW[Wireframe FE]
  Lite --> FEP[Particle FE]
  FEW --> ARB[令牌仲裁 TOKEN_WEIGHT]
  FEP --> ARB
  ARB --> RAST[Bresenham / 精灵 + Z色 + Glow]
  RAST --> FB[DDR FB]
  FB --> DISP[ram-fb / MIPI VDMA]
```

---

## 5. 微架构指标

### 5.1 刷新率（标称）

| 项 | 值 |
|----|-----|
| 标称 | **120 Hz**（\(T_\mathrm{frame}\approx 8.33\,\mathrm{ms}\)） |
| 可选降档 | 60 Hz（配额同比缩放） |
| FPGA 验收 | `wp3d_ip_run_hz(..., 120)`，`PASS: wp3d D0c 120Hz no overrun` |

### 5.2 对等时序预算（产品叙事）【目标/ASIC】

| 阶段 | Wireframe | Particle | 共享 |
|------|-----------|----------|------|
| 几何/剔除 | 1.20 ms | 1.20 ms | — |
| 光栅/色/Glow | 1.60 ms | 1.60 ms | 时可分复用 |
| 合成 | — | — | 0.40 ms |
| 行同步 | — | — | 2.33 ms |

### 5.3 图元配额叙事【目标/ASIC】

| 档位 | Wireframe | Particle |
|------|-----------|----------|
| 单色 @12.5 MHz | ≤417 段/帧 | ≤4k 点/帧 |
| 全彩 @50 MHz | ≤1667 段/帧 | 8k 标称 / 16k Burst |

**【已实现】FPGA：** 单钟 100 MHz；每帧装载 ≤16 顶点/边/粒子；超时以 `STATUS.OVERRUN_*` + `START` 重入检测。

### 5.4 双模输出

| 模式 | `DISP_MODE` | 行为（RTL） |
|------|-------------|-------------|
| `MONO_4BIT` | 0 | Z→绿通道灰阶语义（ARGB 容器） |
| `COLOR_24BIT` | 1 | Z 分段映射近蓝→中青绿→远红紫 |

---

## 6. 关键能力：设计意图 ↔ 实现状态

| 能力 | 状态 | 代码要点 |
|------|------|----------|
| 定点 Q8.8 顶点/粒子 | **已实现** | `wp3d_vertex_t` / `wp3d_particle_t` |
| DDR 流装载 VTX/EDGE/PRT | **已实现** | AXI Master 读 → 片上数组 |
| 单位/MVP 原点 + 屏幕投影 | **已实现** | `ORIGIN_*`；矩阵寄存器已挂，投影以 Q8.8 屏坐标为主路径 |
| 线段 Bresenham + Z 插值写 FB | **已实现** | Wire FE |
| 粒子 `size×size` 精灵 | **已实现** | D1a |
| Frustum：两端均屏外则 drop | **已实现** | D1a `STAT_WF_DROP` |
| Hollow-Z / Point-Z（深度雾阈值） | **已实现（简化）** | `FLAGS` + `DEPTH_FOG`；远 Z Kill |
| Glow-AA 四邻域 | **已实现** | `GLOW_RADIUS≠0` |
| `STEP_P`（life-- + vel 位移） | **已实现** | `size_seed[7:4]` 为 signed vel |
| 脏边位图 `EDGE_DIRTY` | **已实现** | 0=全开；bitN 使能边 N |
| 无向边去重 | **已实现** | `(min,max)` 本帧表 |
| 粒子 slab mask | **已实现（简化）** | `PRT_SLAB_MASK0` bitN≈粒子 N；0=全开 |
| 令牌权重 Ww:Wp | **已实现** | `TOKEN_WEIGHT`；`STAT_TOKENS_*` |
| ATW | **已实现（简化）** | YAW/PITCH→像素平移，钳位 `ATW_MAX_PX`；**非**真仿射/视差 |
| 虚拟遮挡面 Hollow-Z D2b 白皮书级 | **目标** | 现为雾/阈值 Kill |
| 边哈希大表 / 压缩 mesh | **目标** | 现为 CPU 已去重 + 小表去重 |
| Alive Compact / 256-slab DMA | **目标** | 现为 life=0 跳过 + 位图门控 |
| 真 DVFS / 稀疏像素钟门控 | **目标/ASIC** | FPGA 用少写像素代理 |
| Ping-Pong 片上 2MB | **目标/ASIC** | FPGA 用 DDR FB |
| IMU≥200 Hz 预测 | **目标** | 软件写 ATW/原点 |

---

## 7. 数据格式（与 `wp3d_types.h` 一致）

```c
typedef struct wp3d_vertex {
	int16_t x, y, z; /* Q8.8 */
	int16_t pad;
} wp3d_vertex_t;

typedef uint32_t wp3d_edge_t; /* [15:0]=i, [31:16]=j */
#define WP3D_EDGE_PACK(i, j) ...

typedef struct wp3d_particle {
	int16_t x, y, z;   /* Q8.8 */
	uint8_t life;      /* 0 = dead */
	uint8_t size_seed; /* [3:0]=size 1..8, [7:4]=STEP_P vel -8..7 */
} wp3d_particle_t; /* 16 B */
```

软件须在 `START` 前对 DDR 缓冲做 cache flush；读回 FB 前 invalidate。

---

## 8. 寄存器图（与 `wp3d_regs.h` 一致）

约定：32-bit LE；`CTRL.START` 上升沿采样配置。未列保留写 0。

### 8.1 分区

| 偏移 | 用途 |
|------|------|
| `0x000–0x03F` | ID / VER / CTRL / STATUS / IRQ / PERF / FRAME_HZ |
| `0x040–0x07F` | DST FB |
| `0x080–0x0BF` | 模式 / 雾 / Glow / Token / Compose / FLAGS |
| `0x0C0–0x0FF` | MVP `M00`…`M23` |
| `0x100–0x13F` | Wire 流（含 `EDGE_DIRTY` @ `0x11C`） |
| `0x140–0x17F` | Particle 流 |
| `0x180–0x1BF` | 统计 |
| `0x1C0–0x1FF` | ATW |

### 8.2 控制与状态

**CTRL**

| bit | 名 | 说明 |
|-----|----|------|
| 0 | `START` | 启动本帧 |
| 1 | `ABORT` | 中止 → ERR |
| 2 | `IRQ_EN` | 完成中断 |
| 3 | `IRQ_CLR` | 清 IRQ |
| 4 | `EN_WIRE` | 启用线框 |
| 5 | `EN_PARTICLE` | 启用粒子 |
| 6 | `EN_ATW` | 启用 ATW 像素偏移 |
| 7 | `CLEAR_FB` | 开帧清目标（若实现） |

**STATUS：** `BUSY` / `DONE` / `ERR` / `ERR_CODE[15:8]` / `OVERRUN_W` / `OVERRUN_P`

**FLAGS：** `CLEAR_FULL` / `HOLLOW_Z_EN` / `POINT_Z_EN` / `STEP_P_EN`

**STAT_FLAGS bit0：** `ATW` 本帧生效锁存

### 8.3 目标 FB

`DST_LO/HI`、`STRIDE`、`CF`（0=A8, 1=RGB565, **2=ARGB8888**）、`W/H`、`ORIGIN_X/Y`

### 8.4 Wire / Particle / 统计 / ATW

| 偏移 | 名 |
|------|----|
| `0x100/104` | `VTX_LO/HI` |
| `0x108` | `VTX_COUNT` |
| `0x10C/110` | `EDGE_LO/HI` |
| `0x114` | `EDGE_COUNT` |
| `0x118` | `WIRE_QUOTA` |
| `0x11C` | `EDGE_DIRTY` |
| `0x140/144` | `PRT_LO/HI` |
| `0x148` | `PRT_CAPACITY` |
| `0x14C` | `PRT_QUOTA` |
| `0x150/154` | `PRT_SLAB_MASK0/1` |
| `0x158` | `EMIT_CAP` |
| `0x15C` | `STEP_DT` |
| `0x180–19C` | `STAT_WF/PT_DONE/DROP`、`TOKENS_W/P`、`PIX_WRITES`、`STAT_FLAGS` |
| `0x1C0–1CC` | `ATW_YAW/PITCH/MAX_PX/CTRL` |

`TOKEN_WEIGHT`：`[15:0]=Ww`，`[31:16]=Wp`；0 视为 1。

### 8.5 ISA ↔ 寄存器（概念映射）

| 概念 | 动作 |
|------|------|
| `LOAD_V_STREAM` / `LINK_EDGE` | 填 `VTX_*` / `EDGE_*` |
| `LOAD_P_STREAM` | 填 `PRT_*` + slab |
| `STEP_P` | `FLAGS.STEP_P_EN` + `STEP_DT` |
| `SWITCH_MODE` | `DISP_MODE` |
| 姿态 / ATW | `ORIGIN_*` / `ATW_*` + `EN_ATW` |
| 帧触发 | `CTRL.START` |

---

## 9. Wireframe 前端

**【已实现】**

1. AXI 读顶点与边 → 片上 `MAX_E`  
2. `EDGE_DIRTY` 门控；无向去重  
3. Frustum：投影后两端均出屏 → drop  
4. Bresenham + Z 插值；可选 Hollow-Z（相对雾阈值）  
5. 中心像素写 + 可选 Glow 邻域  
6. ATW：写坐标加 `(yaw, pitch)` 像素偏移  

**【目标】** 索引分流相对三角面 ↓66% 带宽（主机侧准备边列表已满足叙事）；块级/虚拟面 Hollow-Z；脏边拓扑常驻 + 仅更 MVP。

---

## 10. Particle 前端

**【已实现】**

1. `life==0` 跳过；slab 位图门控  
2. `size` 精灵块写；Z 色；Point-Z（雾阈值）  
3. `STEP_P`：按 `STEP_DT` 与 `size_seed` 高半字节位移并衰减 life  
4. 与线框令牌交错  

**【目标】** Alive Compact、256 粒子/slab 脏 DMA、Emit Cap 硬实时、完整 Billboard。

结构对比（能效互补，非主从）：

| 因素 | Wireframe | Particle |
|------|-----------|----------|
| 图元 | 线段 | 点 / N×N 精灵 |
| 遮挡 | Hollow-Z | Point-Z |
| 更新 | 脏边 + ATW/原点 | life + STEP_P + slab |

---

## 11. 软件栈

| 层 | 路径 |
|----|------|
| 寄存器/类型 | `hw/wp3d_render_ip/wp3d_regs.h`、`wp3d_types.h`（Zephyr 侧有同步副本） |
| 驱动 | `zephyr/drivers/misc/wp3d_render_ip/` |
| API | `wp3d_ip_load_job` / `run_poll` / `run_hz`（`zephyr/include/wp3d_render_ip.h`） |
| 功能探针 | `zephyr_apps/wp3d_probe` |
| MIPI 同屏 | `zephyr_apps/mipi_m{3..12}_probe` |

**AArch64：** PL MMIO 必须 `DEVICE_MMIO_MAP`；ATW 须置 `job.ctrl_extra |= WP3D_CTRL_EN_ATW`，否则 yaw/pitch 无效。  
线框「转动」展示：软件旋转顶点 +（可选）ATW 平移；ATW  alone 不是 3D 旋转。

---

## 12. 实施切片与板上结果

| 阶段 | 验收串口 | 状态 |
|------|----------|------|
| D0b | `PASS: wp3d dual wire+particle D0b` | ✅ |
| D0c | `PASS: wp3d D0c 120Hz no overrun` | ✅ |
| D1a | `PASS: wp3d D1 frustum+size` | ✅ |
| D2a | `PASS: wp3d D2 hollowz` | ✅ |
| D2b | `PASS: wp3d D2b glow+step` | ✅ |
| D3a | `PASS: wp3d D3 dirty+dedup+slab` | ✅ |
| D4a | `PASS: wp3d D4 token+atw` | ✅ `VER=0x00010008` |

D4a 日志要点：`tok_w/tok_p >= 1`，`STAT_FLAGS` ATW 置位，偏移采样像素非零。

显示通路：M0–M12 已板上 PASS（AuraCore +「矢量」+ 转动线框）；M13 为 SD/`BOOT.BIN`。

---

## 13. 能效 KPI（验收代理）

| KPI | 原型代理 | 目标 |
|-----|----------|------|
| 硬实时 | `overrun_w/p == 0` @120 | 同左 |
| 稀疏写出 | `STAT_PIX_WRITES` ≪ W×H | nJ/vis_px ↓ |
| 配额 | `STAT_*_DROP` 压力下可非 0 | 正常 ≈0 |
| 令牌 | `STAT_TOKENS_W/P` 均 >0（双开时） | 权重可配 |

---

## 14. 后续（未做完的目标项）

1. 加大 `MAX_V/E/P` 或流式不落全表，逼近脑模型密线框 / 8k 粒子叙事（见 §3.1–3.2）  
2. Hollow-Z 虚拟面 / 块级 Z 便签升级  
3. 真 ATW 仿射或时域重投影；IMU 闭环  
4. 从当前 XSA 重生 FSBL，巩固 SD 启动（M13）  
5. ASIC：双钟、DVFS、Ping-Pong SRAM、稀疏 \(F_{pix}\)

---

## 15. 一句话能力清单

1. 固定功能双前端并重 + 令牌  
2. 姿态/原点共享；ATW 像素补头动（简化）  
3. 边索引 + 脏边 + 去重  
4. Frustum / Hollow-Z / Point-Z（简化）  
5. Z→色双模 + Glow-AA  
6. 粒子 life / size / STEP_P / slab 门控  
7. 120 Hz 帧拍 + overrun 统计  
8. 与 `font_vec_ip` 分址共存，可同屏经 DDR→VDMA→MIPI  

---

## 16. 仓库索引

| 路径 | 角色 |
|------|------|
| **本文** `docs/wp3d_auracore_设计.md` | **唯一设计说明书** |
| `hw/wp3d_render_ip/` | RTL + 头文件 |
| `hw/ip_repo/wp3d_render_ip_1.0/` | Vivado 打包 |
| `docs/mipi_display_通路计划.md` | 出屏切片 |
| `docs/assets/brain_model_*` | 参考脑模型 demo 视频与抽帧 |
| `BRINGUP.md` | 整板 bring-up |
