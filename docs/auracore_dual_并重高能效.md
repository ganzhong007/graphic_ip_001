# AuraCore — Wireframe ⊕ Particle 并重高能效架构

> 分支：`WireframeParticle3D`  
> 原则：**双通道对等** — Wireframe 与 Particle 同等优先级、同等能效约束、同等 120 Hz 硬实时资格  
> 日期：2026-08-16  
> 分册：线框细节沿用白皮书模块；粒子细节见 [`auracore_particle_低功耗设计.md`](auracore_particle_低功耗设计.md)；优势展开见 [`auracore_关键优势细化.md`](auracore_关键优势细化.md)

## 1. 并重原则（设计宪法）

| 原则 | 含义 |
|------|------|
| **对等 SLA** | 任一通道不得「吃光 8.33 ms」；两通道均有**硬性时间片**与**硬性图元配额** |
| **对等能效 KPI** | 以 **nJ/可见像素**、**nJ/活跃图元** 考核；两通道各自优化，不牺牲另一方达标 |
| **对等 ISA** | Wire-ISA 与 Particle-ISA 同级；一帧内可交错发射，无主从 |
| **对等 DVFS** | 降频/降压按「双通道总负载」决策，禁止「只保线框、粒子降级为尽力而为」 |
| **共享后端、分离前端** | 投影姿态、Z-LUT、Glow、SRAM/FB、ATW、稀疏像素钟 **共享**；几何前端 **双流水并行** |

**禁止表述（已废止）**：粒子「使用线框剩余时间片」、P3 才补粒子、线框优先合成。

---

## 2. 双前端并行拓扑

```mermaid
flowchart TB
  SoC[SoC / IMU / SLAM] --> ISA[AuraCore ISA 调度器]
  ISA --> WF[Wireframe Front-End]
  ISA --> PF[Particle Front-End]
  WF --> WCull[Hollow-Z + Frustum]
  PF --> PCull[Alive + Point-Z]
  WCull --> MERGE[图元仲裁 / 时间片令牌]
  PCull --> MERGE
  MERGE --> RAST[共用双模光栅 + Z-LUT + Glow]
  RAST --> FB[Ping-Pong SRAM / FPGA FB]
  FB --> DISP[显示 / ATW]
```

- **图元仲裁**：按 **令牌桶** 交替发放（默认 1:1 时间量子）；应用可设 `WEIGHT_W`:`WEIGHT_P`（如 1:1 / 2:1 / 1:2），但 **两者下限配额 > 0**（除非该通道本帧显式关闭）。  
- **超额策略**：各通道超自己配额时 **丢本通道最远/最老图元**，不得挪用另一通道配额。

---

## 3. 120 Hz 对等时序预算（8.33 ms）

光机行同步 **2.33 ms** 共用；剩余 **6.00 ms** 由双通道 **对半** 为默认（可配权重，默认 50/50）：

| 阶段 | Wireframe | Particle | 共享 |
|------|-----------|----------|------|
| 几何 / 剔除 | **1.20 ms** | **1.20 ms** | — |
| 光栅 / 色彩 / Glow | **1.60 ms** | **1.60 ms** | 后端可时分复用同一光栅器 |
| 层合成 | — | — | **0.40 ms** |
| 行同步推出 | — | — | **2.33 ms** |
| **合计** | **2.80 ms 有效算** | **2.80 ms 有效算** | **2.73 ms 共享** |

说明：若光栅器单套，则 1.60+1.60 为**令牌交错**的占用，墙上时钟仍落在 6.00 ms 算窗内；ASIC 可双光栅并行以减时钟。

### 3.1 对等图元配额（@120 Hz，与时钟叙事一致）

| 档位 | Wireframe | Particle |
|------|-----------|----------|
| 单色 12.5 MHz | ≤ **417 段/帧**（50k 段/s） | ≤ **4k 点/帧** |
| 全彩 50 MHz | ≤ **1667 段/帧**（200k 段/s） | ≤ **8k–16k 点/帧**（设计点 8k 标称 / 16k Burst） |

两通道同时满载时，靠 **并行前端 + 令牌** 在 50 MHz 叙事下完成；FPGA @100 MHz 验证双通道同帧 PASS。

---

## 4. 双通道高能效要点（并重清单）

### 4.1 Wireframe（同等苛刻）

| 技术 | 能效作用 |
|------|----------|
| 索引线框分流 + 顶点去重 | 输入带宽 ↓ ~66% |
| Hollow-Z 光栅前 Kill | 不可见段零像素能量 |
| 定点数投影 / 无通用 ALU 阵列 | 控晶体管与动态功耗 |
| 脏边/静态网格 + 仅更新 MVP | 头动时少传几何 |
| 与粒子共享稀疏写出 | 空区域门控 \(F_{pix}\) |

### 4.2 Particle（同等苛刻）

| 技术 | 能效作用 |
|------|----------|
| Alive 压缩 + 脏 slab | 死粒子零翻转 |
| 片上 `STEP_P` | 少 SoC/总线能量 |
| 点精灵 + 短 Glow | nJ/图元低于线段 |
| Point-Z 便签 Kill | 轻量遮挡 |
| Emit Cap | 防突发破坏对等 SLA |

### 4.3 共享后端（两通道共同受益）

- Z-to-RGB / Mono PWM、Glow-AA、Ping-Pong、稀疏像素钟、Hardware ATW  
- **一次**姿态矩阵广播到两前端（头动能量只付一次）

---

## 5. 能效 KPI（双通道并列验收）

| KPI | Wireframe 目标 | Particle 目标 |
|-----|----------------|---------------|
| 硬实时 | 每帧 ≤ 配额且 ≤ 时间片 | 同左 |
| 动态能量 | 优化 **nJ/可见线段像素** | 优化 **nJ/可见粒子像素** |
| 空载 | 本通道图元=0 → 前端钟门控 | 同左 |
| 同帧 | `PASS` 需 **双通道计数器均达标**（若测试启用双通道） |

探针建议：`wf_segs_done` / `pt_alive_done` / `tokens_w` / `tokens_p` / `frame_overrun_w` / `frame_overrun_p`（任一侧 overrun 都 FAIL）。

---

## 6. 实现切片（并重推进，禁止粒子殿后）

| 阶段 | Wireframe | Particle | 共同 |
|------|-----------|----------|------|
| **D0** | 投影 + 线段写 FB | 投影 + 点写 FB | ISA 骨架、FB、120 Hz 帧拍 |
| **D1** | Frustum + Z 色 | life/size + Z 色 | 共用 Z-LUT |
| **D2** | Hollow-Z | Point-Z + STEP_P | Glow-AA |
| **D3** | 脏边/去重表 | Alive/脏 slab | 令牌仲裁、双通道同帧 PASS |
| **D4** | — | — | IMU/ATW、DVFS 策略 |

验收句式示例：`PASS: wp3d dual wire+particle @120`

---

## 7. 文档关系

| 文档 | 角色 |
|------|------|
| 本文 | **并重宪法** + 对等预算/切片 |
| [`auracore_wp3d_微架构指标.md`](auracore_wp3d_微架构指标.md) | 120 Hz / 时钟 |
| [`auracore_particle_低功耗设计.md`](auracore_particle_低功耗设计.md) | Particle 模块细节（服从并重） |
| [`wp3d_render_ip_命名.md`](wp3d_render_ip_命名.md) | 命名 |

Wireframe 模块级白皮书（Splitter / Hollow-Z / Ultra-SRAM）继续有效，但必须在 **对等时间片** 下解读，不得独占光栅窗。
