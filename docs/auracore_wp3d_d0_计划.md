# WP3D / AuraCore ? D0?D4 ????

> RTL?`hw/wp3d_render_ip/` @ `0x80020000`

## ????

| ? | ??? |
|----|--------|
| D0b | `PASS: wp3d dual wire+particle D0b` |
| D0c | `PASS: wp3d D0c 120Hz no overrun` |
| D1a | `PASS: wp3d D1 frustum+size` |
| D2a | `PASS: wp3d D2 hollowz` |
| D2b | `PASS: wp3d D2b glow+step` |
| D3a | `PASS: wp3d D3 dirty+dedup+slab` |
| D4a | `PASS: wp3d D4 token+atw` |

## D4a?VER `0x00010008`?2026-08-17?

- `TOKEN_WEIGHT` Ww:Wp ????
- `CTRL.EN_ATW` + YAW/PITCH/MAX ????
- `STAT_FLAGS[0]` ATW ????

```
D4a ret=0 tok_w/tok_p >=1 flags ATW sample18!=0
PASS: wp3d D4 token+atw
```

????DVFS / ???? / MIPI ???
