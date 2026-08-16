# AuraCore — 三维 Particle 低功耗高能效设计

> 分支：`WireframeParticle3D`  
> 隶属：AuraCore / `wp3d_render_ip`  
> 刷新率标称：**120 Hz**（\(T_\mathrm{frame}=8.33\,\mathrm{ms}\)）  
> **地位：与 Wireframe 并重**（见 [`auracore_dual_并重高能效.md`](auracore_dual_并重高能效.md)）  
> 日期：2026-08-16

## 0. 目标与边界

Particle 与 Wireframe **对等 SLA / 对等能效 KPI / 对等 ISA**。  
**共享**：投影/姿态、Z-LUT、Glow-AA、帧缓冲/稀疏写出、ATW、光栅后端（时分或双实例）。  
**不共享**：索引线框分流、Hollow-Z 面域（粒子用 Point-Z）。

| 做 | 不做（首版） |
|----|--------------|
| 点精灵 / 小十字 / 1–4 px 辉光点 | 完整网格粒子、流体 SPH、通用计算着色器 |
| 定点数位姿 + 寿命衰减 | IEEE-754 粒子物理全精度 |
| 与线框同帧合成（令牌仲裁，默认对等） | 「剩余时间片尽力绘制」 |
| DVFS：按双通道总负载 | 片外 LPDDR 粒子缓存 |

---

## 1. 与 Wireframe 的能效对比（互补，非主从）

| 因素 | Wireframe | Particle |
|------|-----------|----------|
| 图元 | 线段 | 点 / 2×2 精灵 |
| 平均写像素/图元 | 较高 | 较低 |
| 拓扑成本 | 去重表 + 边 | 无边 |
| 遮挡 | Hollow-Z | Point-Z |
| 更新 | 脏边 / MVP | Alive + 脏 slab + STEP_P |

两者优化目标相同：**最低 nJ/可见像素**，在各自硬配额内跑满视觉质量。

---

## 2. 数据通路

```mermaid
flowchart TB
  SoC[主 SoC / IMU] --> CMD[Particle-ISA]
  CMD --> PEM[Emit / Update 定点数]
  PEM --> PROJ[共用 MVP]
  PROJ --> ZCOL[Z-to-RGB / Mono]
  ZCOL --> GLOW[Glow-AA 点核]
  GLOW --> ARB[与 Wireframe 令牌仲裁]
  ARB --> FB[SRAM / DDR FB]
```

### 2.1 结构

```text
AuraParticle (16 B)
  pos.x,y,z : Q8.8 / Q10.6
  life      : u8
  size      : u4
  seed      : u4
  // 可选 +8 B：vel.xyz + pad
```

- 全彩标称活跃：**8k/帧**（Burst 16k）；单色：**4k/帧**。  
- 时间片：**与线框对等**（默认各 2.80 ms 有效算窗），见并重文档 §3。

### 2.2 高能效更新

1. Alive Compact  
2. Dirty Slab DMA  
3. On-chip `STEP_P`  
4. Emit Cap（防突发破坏对等 SLA）

---

## 3. 模块（摘要）

- Front-End：Emit/Recycle、Alive Scanner、可选 Billboard Stub  
- Depth：Point-Z 便签  
- Color/Glow：复用双模管线  
- 合成：令牌交错写入，默认权重 1:1  

超额：只丢**本通道**最远/最老粒子。

---

## 4. Particle-ISA（与 Wire-ISA 同级）

`LOAD_P_STREAM` / `EMIT_BURST` / `STEP_P` / `SET_P_CAP` / `COMPOSE_WEIGHT`  
共用：`SWITCH_MODE` / `SET_DEPTH_FOG` / `SET_GLOW_RADIUS` / 姿态矩阵  

---

## 5. FPGA 切片（与线框 D0 同步，不殿后）

| 阶段 | 内容 |
|------|------|
| **D0 / Pp0** | 点投影写 FB（与线段 D0 同里程碑） |
| D1 | life/size + Z 色 |
| D2 | Point-Z + STEP_P + Glow |
| D3 | Alive/脏 slab + 令牌仲裁双通道 PASS |

验收：`PASS: wp3d dual wire+particle @120`（双通道均启用时）。
