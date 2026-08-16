# AuraCore / WP3D — AXI-Lite 寄存器图（D0 起）

> IP：`wp3d_render_ip`  
> 短 ID：`WP3D` = `0x57503344`  
> 默认建议基址（与 font_vec `0x80010000` 错开）：**`0x80020000`**，窗长 64 KB  
> 头文件：[`hw/wp3d_render_ip/wp3d_regs.h`](../hw/wp3d_render_ip/wp3d_regs.h)  
> 日期：2026-08-16

约定：32-bit LE；未列位保留写 0；`CTRL.START` 上升沿采样全部配置。

---

## 0. 总览分区

| 偏移范围 | 用途 |
|----------|------|
| `0x000–0x03F` | 识别 / 控制 / 状态 / 性能 |
| `0x040–0x07F` | 显示目标 FB |
| `0x080–0x0BF` | 模式 / 雾化 / Glow / 令牌权重 |
| `0x0C0–0x0FF` | MVP 姿态矩阵（广播两前端） |
| `0x100–0x13F` | Wireframe 流描述 |
| `0x140–0x17F` | Particle 流描述 |
| `0x180–0x1BF` | 帧配额 / 计数器（只读统计） |
| `0x1C0–0x1FF` | ATW / 杂项 |

---

## 1. 识别与控制

| 偏移 | 名 | 访问 | 说明 |
|------|----|------|------|
| `0x000` | `ID` | R | `0x57503344`（'WP3D'） |
| `0x004` | `VER` | R | D0：`0x00010000` |
| `0x008` | `CTRL` | R/W | 见位域 |
| `0x00C` | `STATUS` | R | 见位域 |
| `0x010` | `IRQ_STATUS` | R/W1C | bit0=frame_done |
| `0x014` | `PERF_CYCLES` | R | 本帧 \(F_{core}\) 周期数 |
| `0x018` | `FRAME_HZ` | R/W | 标称 120；软约束/文档用，硬件可用作超时分频 |

### CTRL

| bit | 名 | 说明 |
|-----|----|------|
| 0 | `START` | 写 1 启动本帧（脉冲） |
| 1 | `ABORT` | 中止，STATUS.ERR |
| 2 | `IRQ_EN` | 完成中断使能 |
| 3 | `IRQ_CLR` | 清 IRQ |
| 4 | `EN_WIRE` | 本帧启用 Wireframe |
| 5 | `EN_PARTICLE` | 本帧启用 Particle |
| 6 | `EN_ATW` | 允许 ATW 补偿路径 |
| 7 | `CLEAR_FB` | 开帧前清目标（矩形或全屏，由 FLAGS） |

并重默认：`EN_WIRE | EN_PARTICLE` 同开。

### STATUS

| bit | 名 |
|-----|----|
| 0 | `BUSY` |
| 1 | `DONE` |
| 2 | `ERR` |
| 8–15 | `ERR_CODE` |
| 16 | `OVERRUN_W` |
| 17 | `OVERRUN_P` |

---

## 2. 显示目标

| 偏移 | 名 | 说明 |
|------|----|------|
| `0x040` | `DST_LO` | FB 物理地址低 32 |
| `0x044` | `DST_HI` | 高 32（若 32-bit 地址则 0） |
| `0x048` | `DST_STRIDE` | 字节步长 |
| `0x04C` | `DST_CF` | 0=A8, 1=RGB565, 2=ARGB8888 |
| `0x050` | `DST_W` | 像素宽 |
| `0x054` | `DST_H` | 像素高 |
| `0x058` | `ORIGIN_X` | 视口原点 |
| `0x05C` | `ORIGIN_Y` | |

D0 建议：小分辨率（如 320×240 ARGB）写 `ram-fb` 同缓冲便于探针。

---

## 3. 模式与美学

| 偏移 | 名 | 说明 |
|------|----|------|
| `0x080` | `DISP_MODE` | 0=MONO_4BIT, 1=COLOR_24BIT |
| `0x084` | `DEPTH_FOG` | 雾化强度 0–255 |
| `0x088` | `GLOW_RADIUS` | 辉光半径（像素编码） |
| `0x08C` | `TOKEN_WEIGHT` | `[15:0]=W_w`, `[31:16]=W_p`；0 视为 1；硬件保证 min 令牌 |
| `0x090` | `COMPOSE` | 0=WIRE_THEN_P（默认）, 1=P_THEN_WIRE, 2=Z_BUCKET |
| `0x094` | `FLAGS` | bit0=CLEAR_FULL, bit1=HOLLOW_Z_EN, bit2=POINT_Z_EN, bit3=STEP_P_EN |

---

## 4. MVP 矩阵（Q1.15 或 Q3.12，软件约定）

行主序 3×4（投影用），每元素 int32：

| 偏移 | 名 |
|------|----|
| `0x0C0` | `M00` |
| `0x0C4` | `M01` |
| `0x0C8` | `M02` |
| `0x0CC` | `M03` |
| `0x0D0` | `M10` |
| `0x0D4` | `M11` |
| `0x0D8` | `M12` |
| `0x0DC` | `M13` |
| `0x0E0` | `M20` |
| `0x0E4` | `M21` |
| `0x0E8` | `M22` |
| `0x0EC` | `M23` |

`START` 时锁存，帧内不变；ATW 用另组增量寄存器（见下）。

---

## 5. Wireframe 流

| 偏移 | 名 | 说明 |
|------|----|------|
| `0x100` | `VTX_LO/HI` | 顶点数组 PA（`wp3d_vertex_t[]`） |
| `0x108` | `VTX_COUNT` | 顶点数 |
| `0x10C` | `EDGE_LO/HI` | 边索引 PA（`uint32` 打包 `i16:j16` 或两 u16） |
| `0x114` | `EDGE_COUNT` | 边数（≤ 帧配额） |
| `0x118` | `WIRE_QUOTA` | 本帧最大处理边数（硬上限） |

---

## 6. Particle 流

| 偏移 | 名 | 说明 |
|------|----|------|
| `0x140` | `PRT_LO/HI` | `wp3d_particle_t[]` PA |
| `0x148` | `PRT_CAPACITY` | 槽位数 |
| `0x14C` | `PRT_QUOTA` | 本帧最大活跃处理数 |
| `0x150` | `PRT_SLAB_MASK0` | 脏 slab 位图低 32（每 bit=256 粒子） |
| `0x154` | `PRT_SLAB_MASK1` | 高 32 |
| `0x158` | `EMIT_CAP` | 本帧最大新发射 |
| `0x15C` | `STEP_DT` | `STEP_P` 的 dt 编码 |

---

## 7. 统计（只读，DONE 后有效）

| 偏移 | 名 |
|------|----|
| `0x180` | `STAT_WF_DONE` | 实际完成边数 |
| `0x184` | `STAT_WF_DROP` | 丢弃边数 |
| `0x188` | `STAT_PT_DONE` | 完成粒子数 |
| `0x18C` | `STAT_PT_DROP` | 丢弃粒子数 |
| `0x190` | `STAT_TOKENS_W` | 消耗令牌 W |
| `0x194` | `STAT_TOKENS_P` | 消耗令牌 P |
| `0x198` | `STAT_PIX_WRITES` | 有效像素写次数 |
| `0x19C` | `STAT_FLAGS` | bit0/1 = overrun W/P 锁存 |

---

## 8. ATW

| 偏移 | 名 | 说明 |
|------|----|------|
| `0x1C0` | `ATW_YAW` | 补偿角（定点） |
| `0x1C4` | `ATW_PITCH` | |
| `0x1C8` | `ATW_MAX_PX` | 最大平移像素钳位 |
| `0x1CC` | `ATW_CTRL` | bit0=FORCE_ATW_THIS_FRAME |

---

## 9. ISA ↔ 寄存器对照

| ISA 概念 | 寄存器动作 |
|----------|------------|
| `LOAD_V_STREAM` / `LINK_EDGE` | 填 `VTX_*` / `EDGE_*` |
| `LOAD_P_STREAM` | 填 `PRT_*` + slab mask |
| `SWITCH_MODE` | `DISP_MODE` |
| `SET_DEPTH_FOG` / `SET_GLOW_RADIUS` | 对应寄存器 |
| `STEP_P` | `FLAGS.STEP_P_EN` + `STEP_DT` |
| `EMIT_BURST` | `EMIT_CAP` |
| 姿态更新 | 写 `M**` 后 `START` |

---

## 10. D0 最小验收（RTL）

1. 读 `ID`/`VER`  
2. 写 `CTRL.START` → `STATUS.DONE`（stub 可空跑）  
3. 后续 D0 功能：单位阵 MVP + 固定边/点列表 → 写 FB 非零像素  

软件期望串口：`PASS: wp3d D0 lite alive` → 再 `PASS: wp3d dual wire+particle @120`。
