# AuraCore / WP3D — 微架构指标（刷新率锁定）

> 分支：`WireframeParticle3D`  
> 产品名：AuraCore GPU（AR 眼镜 **Wireframe ⊕ Particle 并重**）  
> FPGA IP 名：`wp3d_render_ip`（短 ID `WP3D`）  
> 日期：2026-08-16  
> **并重宪法：** [`auracore_dual_并重高能效.md`](auracore_dual_并重高能效.md)  
> **优势细化：** [`auracore_关键优势细化.md`](auracore_关键优势细化.md)  
> **寄存器图：** [`auracore_wp3d_寄存器图.md`](auracore_wp3d_寄存器图.md)  
> **D0 计划：** [`auracore_wp3d_d0_计划.md`](auracore_wp3d_d0_计划.md)

## 1. 已锁定：姿态/渲染刷新率

| 项 | 值 |
|----|-----|
| **标称刷新率** | **120 Hz** |
| 帧周期 | \(T_\mathrm{frame} = 1/120 \approx 8.333\,\mathrm{ms}\) |
| 省电降档（可选） | 60 Hz（双通道配额同比缩放） |
| 姿态源 | IMU（≥200 Hz + 预测）或 SLAM；每帧广播 MVP 至**两前端** |

## 2. 时钟与吞吐

| 配置 | Wireframe | Particle |
|------|-----------|----------|
| 单色 @12.5 MHz | ≤50k 段/s → ≈417 段/帧 | ≤4k 点/帧 |
| 全彩 @50 MHz | ≤200k 段/s → ≈1667 段/帧 | ≤8k 点/帧（Burst 16k） |

工程核钟：单色 **12.5 MHz** / 全彩 **50 MHz**（Burst 75 MHz）。  
两通道**并行前端 + 令牌仲裁**，粒子**不**使用「线框剩余时间」。

FPGA 原型：`pl_clk0 @ 100 MHz`，双通道同帧验证。

## 3. 双模输出

| 模式 | 面板 | 色管线 |
|------|------|--------|
| `MONO_4BIT` | Micro-LED / 光波导 | 深度→4-bit 灰阶/PWM |
| `COLOR_24BIT` | Micro-OLED / Birdbath | Z-LUT → RGB + Glow-AA |

## 4. 对等时序预算（8.33 ms）

| 阶段 | Wireframe | Particle | 共享 |
|------|-----------|----------|------|
| 几何/剔除 | 1.20 ms | 1.20 ms | — |
| 光栅/色彩 | 1.60 ms | 1.60 ms | 时可分复用后端 |
| 合成 | — | — | 0.40 ms |
| 行同步 | — | — | 2.33 ms |

## 5. 并重实现切片

| 阶段 | Wireframe | Particle |
|------|-----------|----------|
| D0 | 线段写 FB | 点写 FB |
| D1 | Frustum + Z 色 | life/size + Z 色 |
| D2 | Hollow-Z + Glow | Point-Z + STEP_P + Glow |
| D3 | 去重/脏边 | Alive/脏 slab + 令牌双 PASS |
| D4 | IMU/ATW/DVFS（共同） | 同左 |

验收：`PASS: wp3d dual wire+particle @120`

## 6. 命名

| 概念名 | 工程名 |
|--------|--------|
| AuraCore GPU | 产品 |
| WP3D Render IP | `wp3d_render_ip` |
| 短 ID | `WP3D` |

详见 [`wp3d_render_ip_命名.md`](wp3d_render_ip_命名.md)。

建议 Lite 基址：`0x80020000`。
