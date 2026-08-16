# WP3D / AuraCore ? D0?D2 ????

> ??????? [`auracore_wp3d_????.md`](auracore_wp3d_????.md)  
> RTL?`hw/wp3d_render_ip/`  
> ?? Lite ???`0x80020000`?? font_vec `0x80010000` ???

## ??

| ? | ?? | ?? |
|----|------|------|
| D0a | Lite?`ID/VER/CTRL/STATUS`?START?DONE | `PASS: wp3d D0 lite alive` |
| D0b | Master ??/? + ? FB????? | `PASS: wp3d dual wire+particle D0b` |
| D0c | 120 Hz ????? | `PASS: wp3d D0c 120Hz no overrun` |
| D1a | ???? + ?? size ?? | `PASS: wp3d D1 frustum+size` |
| D2a | Hollow-Z / Point-Z | `PASS: wp3d D2 hollowz` |
| D2b | Glow-AA + STEP_P | `PASS: wp3d D2b glow+step` |

## ?????2026-08-17?

### D0b
```
PASS: wp3d dual wire+particle D0b
```

### D0c
```
PASS: wp3d D0c 120Hz no overrun
```

### D1a
```
PASS: wp3d D1 frustum+size
```

### D2a
```
PASS: wp3d D2 hollowz
```

### D2b
```
VER=00010006
D2b ret=0 pix=980 nz=572 pt_drop=1
PASS: wp3d D2b glow+step
```

??? **D3**?????/?? + ?? Alive/? slab?
