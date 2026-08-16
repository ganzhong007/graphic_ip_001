# WP3D Render IP — 命名与定位

> 分支：`WireframeParticle3D`  
> 日期：2026-08-16  
> 产品别名：**AuraCore GPU**（AR 智能眼镜线框/粒子专属）  
> 刷新率：**120 Hz 标称**（见 [`auracore_wp3d_微架构指标.md`](auracore_wp3d_微架构指标.md)）

## 官方名称

| 用途 | 名称 |
|------|------|
| 产品名 | **AuraCore** / **WP3D Render IP**（Wireframe & Particle 3D） |
| Vivado IP | `wp3d_render_ip`（版本如 `1.0`） |
| 短 ID / 寄存器魔术字 | `WP3D` |
| Zephyr compatible | `vg,wp3d-render-ip` |
| 驱动前缀 | `wp3d_` |

曾用名（废弃）：`WireframePartical` / `WireframeParticalRenderIP`（拼写错误，且未体现 3D）。

## 定位

专属 PL 渲染 IP，**Wireframe 与 Particle 并重**：

1. **三维 Wireframe**（线框网格 / 边列表）— 高能效固定功能前端  
2. **三维 Particle**（粒子点 / 精灵）— 对等 SLA / 对等时间片 / 对等 ISA  

二者共享姿态、Z-LUT、Glow、FB/ATW；分离几何前端，令牌仲裁，禁止主从。  
详见 [`auracore_dual_并重高能效.md`](auracore_dual_并重高能效.md)。

与 `font_vec_ip`（矢量字体光栅）并列，可同 BD 挂载、分址分 IRQ。

## 非目标（首版）

实体填充、全局光照、通用 GPU。首版双通道定点数投影与写帧缓冲（并重切片 D0 起）。
