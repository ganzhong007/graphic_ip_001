"""Bit-accurate-ish model of P1a EE scan for the probe rect."""
from __future__ import annotations

Q88 = lambda v: v << 8
W = H = 32
ALPHA = 0xFE
INIT = 0xA5

# Outline like probe
segs = [
    (0, Q88(8), Q88(8)),   # MOVE
    (1, Q88(24), Q88(8)),  # LINE
    (1, Q88(24), Q88(24)), # LINE
    (1, Q88(8), Q88(24)),  # LINE
    (4, 0, 0),             # CLOSE
    (5, 0, 0),             # END
]


def trunc_q(q: int) -> int:
    # arithmetic >>> 8 on int16
    q = q & 0xFFFF
    if q >= 0x8000:
        q -= 0x10000
    return q >> 8


def build_edges():
    edges = []
    cur_x = cur_y = ps_x = ps_y = 0
    for op, x0, y0 in segs:
        sx, sy = trunc_q(x0), trunc_q(y0)
        if op == 0:  # MOVE
            cur_x = ps_x = sx
            cur_y = ps_y = sy
        elif op == 1:  # LINE
            if cur_y != sy:
                x_a, y_a, x_b, y_b = cur_x, cur_y, sx, sy
                if y_a > y_b:
                    x_a, x_b = x_b, x_a
                    y_a, y_b = y_b, y_a
                edges.append((x_a, y_a, x_b, y_b))
            cur_x, cur_y = sx, sy
        elif op == 4:  # CLOSE
            if cur_y != ps_y:
                x_a, y_a, x_b, y_b = cur_x, cur_y, ps_x, ps_y
                if y_a > y_b:
                    x_a, x_b = x_b, x_a
                    y_a, y_b = y_b, y_a
                edges.append((x_a, y_a, x_b, y_b))
            cur_x, cur_y = ps_x, ps_y
        elif op == 5:
            break
    return edges


def xing(edge, y):
    x0, y0, x1, y1 = edge
    if not (y >= y0 and y < y1):
        return None
    if x0 == x1:
        return x0
    dx = x1 - x0
    dy = y1 - y0
    dy_scan = y - y0
    # Verilog signed toward-zero div
    return x0 + (dx * dy_scan) // dy


def raster(edges):
    out = [INIT] * (W * H)
    for y in range(H):
        xs = []
        for e in edges:
            x = xing(e, y)
            if x is not None:
                xs.append(x)
        xs.sort()
        for i in range(0, len(xs) - 1, 2):
            lo, hi = xs[i], xs[i + 1]
            if lo < 0:
                lo = 0
            if lo >= W:
                lo = W
            if hi < 0:
                hi = 0
            if hi >= W:
                hi = W
            for x in range(lo, hi):
                out[y * W + x] = ALPHA
    return out


def main():
    edges = build_edges()
    print("edges:", edges)
    out = raster(edges)
    for y in range(H):
        row = out[y * W : (y + 1) * W]
        if any(b == ALPHA for b in row):
            runs = []
            i = 0
            while i < W:
                j = i
                while j < W and row[j] == row[i]:
                    j += 1
                if row[i] == ALPHA:
                    runs.append(f"fe@{i}-{j-1}")
                i = j
            print(f"y={y}: {','.join(runs)}")
    print("filled", sum(1 for b in out if b == ALPHA))


if __name__ == "__main__":
    main()
