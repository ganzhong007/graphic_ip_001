#!/usr/bin/env python3
"""Host-side replay of M14 project()+clamp for all yaw steps."""
from __future__ import annotations

import math
from pathlib import Path

SIN = [
    0, 3212, 6393, 9512, 12540, 15446, 18204, 20787,
    23170, 25329, 27245, 28898, 30273, 31356, 32137, 32609,
    32767, 32609, 32137, 31356, 30273, 28898, 27245, 25329,
    23170, 20787, 18204, 15446, 12540, 9512, 6393, 3212,
    0, -3212, -6393, -9512, -12540, -15446, -18204, -20787,
    -23170, -25329, -27245, -28898, -30273, -31356, -32137, -32609,
    -32767, -32609, -32137, -31356, -30273, -28898, -27245, -25329,
    -23170, -20787, -18204, -15446, -12540, -9512, -6393, -3212,
]
CX, CY = 60, 62
C = 48


def isin(a: int) -> int:
    return SIN[a & 63]


def icos(a: int) -> int:
    return SIN[(a + 16) & 63]


def clamp_scr(v: int) -> int:
    if v < 2:
        return 2
    if v > 117:
        return 117
    return v


def project_raw(x: int, y: int, z: int, yaw: int) -> tuple[int, int, int, int, int]:
    cs, sn = icos(yaw), isin(yaw)
    x1 = (x * cs - z * sn) >> 15
    z1 = (x * sn + z * cs) >> 15
    y1 = (y * 7) >> 3
    px = CX + x1 + (z1 >> 1)
    py = CY - y1 + (z1 >> 2)
    pz = 40 + (z1 + 50)
    return px, py, pz, x1, z1


def dist(a, b) -> float:
    return math.hypot(a[0] - b[0], a[1] - b[1])


def grid_segments(yaw: int):
    y = -C
    segs = []
    for i in range(5):
        z = -C + i * (2 * C) // 4
        segs.append(((-C, y, z), (C, y, z), f"gx{i}"))
    for i in range(5):
        x = -C + i * (2 * C) // 4
        segs.append(((x, y, -C), (x, y, C), f"gz{i}"))
    out = []
    for p0, p1, name in segs:
        r0 = project_raw(*p0, yaw)
        r1 = project_raw(*p1, yaw)
        u0, u1 = (r0[0], r0[1]), (r1[0], r1[1])
        c0, c1 = (clamp_scr(r0[0]), clamp_scr(r0[1])), (
            clamp_scr(r1[0]),
            clamp_scr(r1[1]),
        )
        clamped = (r0[0] != c0[0] or r0[1] != c0[1] or r1[0] != c1[0] or r1[1] != c1[1])
        lu, lc = dist(u0, u1), dist(c0, c1)
        out.append(
            {
                "name": name,
                "uncl": lu,
                "cl": lc,
                "ratio": (lc / lu) if lu > 1e-6 else 1.0,
                "hit": clamped,
                "u0": u0,
                "u1": u1,
                "c0": c0,
                "c1": c1,
                "out": (
                    u0[0] < 0 or u0[0] >= 120 or u0[1] < 0 or u0[1] >= 120,
                    u1[0] < 0 or u1[0] >= 120 or u1[1] < 0 or u1[1] >= 120,
                ),
            }
        )
    return out


def cube_edges(yaw: int):
    p = [
        (-C, -C, -C),
        (C, -C, -C),
        (C, C, -C),
        (-C, C, -C),
        (-C, -C, C),
        (C, -C, C),
        (C, C, C),
        (-C, C, C),
    ]
    e = [
        (0, 1),
        (1, 2),
        (2, 3),
        (3, 0),
        (4, 5),
        (5, 6),
        (6, 7),
        (7, 4),
        (0, 4),
        (1, 5),
        (2, 6),
        (3, 7),
    ]
    pr = [project_raw(*q, yaw) for q in p]
    edges = []
    for a, b in e:
        z_avg = (pr[a][2] + pr[b][2]) / 2
        lu = dist((pr[a][0], pr[a][1]), (pr[b][0], pr[b][1]))
        lc = dist(
            (clamp_scr(pr[a][0]), clamp_scr(pr[a][1])),
            (clamp_scr(pr[b][0]), clamp_scr(pr[b][1])),
        )
        edges.append((z_avg, lu, lc, a, b))
    return pr, edges


def brain_points(yaw: int):
    pts = []
    for s in range(16):
        env = isin((s * 32) // 15)
        if env < 2500 and (s == 0 or s == 15):
            continue
        rx = 8 + (38 * env) // 32767
        rz = 6 + (28 * env) // 32767
        y = -36 + s * 72 // 15
        zbias = (s - 6) * 1
        for k in range(12):
            a = (k * 64) // 12
            cs, sn = icos(a), isin(a)
            ac = cs if cs >= 0 else -cs
            cleft = 150 + (ac * 106) // 32767
            wrinkle = 256 + (isin(a * 3) // 400)
            x = (((rx * cs) // 32767) * cleft) // 256
            z = (((rz * sn) // 32767) * wrinkle) // 256 + zbias
            px, py, pz, *_ = project_raw(x, y, z, yaw)
            pts.append((px, py, pz, clamp_scr(px), clamp_scr(py)))
    return pts


def line_samples(x0, y0, z0, x1, y1, z1, n=24):
    for i in range(n + 1):
        t = i / n
        yield (
            x0 + (x1 - x0) * t,
            y0 + (y1 - y0) * t,
            z0 + (z1 - z0) * t,
        )


def occlusion_stats(yaw: int):
    """Painter error: brain drawn last covers cube edges that are nearer."""
    pr, edges = cube_edges(yaw)
    brain = brain_points(yaw)
    wrong_brain_over_near_cube = 0
    samples = 0
    for z_avg, _lu, _lc, a, b in edges:
        for bx, by, bz, *_ in brain:
            for sx, sy, sz in line_samples(
                pr[a][0], pr[a][1], pr[a][2], pr[b][0], pr[b][1], pr[b][2]
            ):
                if abs(sx - bx) <= 1.5 and abs(sy - by) <= 1.5:
                    samples += 1
                    # nearer = smaller pz (see project_raw)
                    if sz < bz - 4:
                        wrong_brain_over_near_cube += 1
    return samples, wrong_brain_over_near_cube


def main():
    lines = []
    lines.append("# M14 per-yaw pixel / geometry audit")
    lines.append("")
    lines.append("Replay of `project()` + `clamp_scr()` (canvas 120×120, cube half=48).")
    lines.append("")
    lines.append("| yaw | grid clamp hits | max |cl|/|uncl| | max clamped px | max unclamped px | cube clamp hits | occ. samples | brain covers nearer cube |")
    lines.append("|-----|-----------------|-------------------|-----------------|------------------|-----------------|--------------|--------------------------|")
    worst_ratio = 0.0
    worst_yaw = 0
    occ_total = 0
    occ_wrong = 0
    for yaw in range(64):
        gs = grid_segments(yaw)
        hits = sum(1 for g in gs if g["hit"])
        max_r = max(g["ratio"] for g in gs)
        max_cl = max(g["cl"] for g in gs)
        max_un = max(g["uncl"] for g in gs)
        _pr, ce = cube_edges(yaw)
        cube_hit = sum(
            1
            for z, lu, lc, a, b in ce
            if abs(lc - lu) > 1.0
        )
        samp, wrong = occlusion_stats(yaw)
        occ_total += samp
        occ_wrong += wrong
        if max_r > worst_ratio:
            worst_ratio = max_r
            worst_yaw = yaw
        if yaw % 4 == 0 or max_r > 1.15:
            lines.append(
                f"| {yaw:3d} | {hits:2d}/10 | {max_r:5.2f} | {max_cl:6.1f} | {max_un:6.1f} | {cube_hit:2d}/12 | {samp:4d} | {wrong:4d} |"
            )
    lines.append("")
    lines.append(f"Worst grid stretch yaw={worst_yaw} ratio={worst_ratio:.2f}")
    lines.append(f"Occlusion overlaps (all yaw): samples={occ_total} painter-wrong={occ_wrong}")
    lines.append("")
    lines.append("## Worst-yaw grid segments")
    for g in grid_segments(worst_yaw):
        lines.append(
            f"- {g['name']}: uncl={g['uncl']:.1f} cl={g['cl']:.1f} ratio={g['ratio']:.2f} "
            f"raw={g['u0']}->{g['u1']} clamped={g['c0']}->{g['c1']} out={g['out']}"
        )
    out = Path(__file__).resolve().parent / "m14_brain_frame_audit.md"
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"wrote {out}")
    print(f"worst_yaw={worst_yaw} ratio={worst_ratio:.2f} occ_wrong={occ_wrong}/{occ_total}")


if __name__ == "__main__":
    main()
