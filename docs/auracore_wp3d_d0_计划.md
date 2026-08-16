# WP3D / AuraCore — D0 实施切片

> 前置：寄存器图 [`auracore_wp3d_寄存器图.md`](auracore_wp3d_寄存器图.md)  
> RTL：`hw/wp3d_render_ip/`  
> 建议 Lite 基址：`0x80020000`（与 font_vec `0x80010000` 错开）

## 目标

| 步 | 内容 | 验收 |
|----|------|------|
| D0a | Lite：`ID/VER/CTRL/STATUS`，START→DONE | `PASS: wp3d D0 lite alive` |
| D0b | Master 读边/点 + 投影 + 写 FB（双通道令牌） | `PASS: wp3d dual wire+particle D0b` |
| D0c | 120 Hz 软定时连发 | `PASS: wp3d D0c 120Hz no overrun` |

## 板上结果

### D0b（2026-08-17）

```
ID=57503344 VER=00010002
run ret=0 STATUS=00000002
stat wf=4 pt=4 pix=198 fb_nonzero=194
PASS: wp3d dual wire+particle D0b
```

根因修复：START 当拍用组合逻辑 `start_run_wire/prt` 决定 DDR 装载（避免 NBA 跳过读回）。

### D0c（2026-08-17）

```
ID=57503344 VER=00010003
D0c frames=120 hz=120 ret=0 overruns=0 max_perf=8678 elapsed_ms=1000
PASS: wp3d D0c 120Hz no overrun
```

### D1a（2026-08-17）

```
D1a ret=0 drop=1 pix=225 nz=221
PASS: wp3d D1 frustum+size
```

### D2a（2026-08-17）

```
VER=00010005
D2a wf_drop>=1 pt_drop>=1
PASS: wp3d D2 hollowz
```

下一刀 **D2b**：Glow-AA / `STEP_P`；其后 D3 去重与脏 slab。
