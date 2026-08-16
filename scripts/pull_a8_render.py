"""Capture Zephyr A8 UART dump and save PNG(s) for local viewing."""
from __future__ import annotations

import re
import sys
import time
from pathlib import Path

import serial
from PIL import Image

ROOT = Path(r"C:\Users\EDY\Documents\openproj001\vg\vg_font")
OUT_DIR = ROOT / "vivado_font_vec" / "out"
OUT_DIR.mkdir(parents=True, exist_ok=True)


def parse_dumps(text: str) -> dict[str, tuple[int, int, bytes]]:
    dumps: dict[str, tuple[int, int, bytes]] = {}
    for m in re.finditer(
        r"BEGIN_A8\s+(\d+)\s+(\d+)\s+(\w+)\s*\n(.*?)END_A8\s+\3",
        text,
        re.S,
    ):
        w, h, name, body = int(m.group(1)), int(m.group(2)), m.group(3), m.group(4)
        hexstr = re.sub(r"[^0-9a-fA-F]", "", body)
        data = bytes.fromhex(hexstr)
        expect = w * h
        if len(data) != expect:
            raise SystemExit(f"{name}: got {len(data)} bytes, want {expect}")
        dumps[name] = (w, h, data)
    return dumps


def a8_to_rgb_png(path: Path, w: int, h: int, data: bytes, scale: int = 16) -> None:
    # Map A8: 0xA5 (uninit) -> dark gray, filled alpha -> white-ish
    rgb = bytearray(w * h * 3)
    for i, a in enumerate(data):
        if a == 0xA5:
            r = g = b = 40
        else:
            r = g = b = a
        o = i * 3
        rgb[o : o + 3] = bytes((r, g, b))
    img = Image.frombytes("RGB", (w, h), bytes(rgb))
    if scale > 1:
        img = img.resize((w * scale, h * scale), Image.Resampling.NEAREST)
    img.save(path)
    print(f"wrote {path} ({w}x{h} @{scale}x)")


def main() -> int:
    port = "COM3"
    baud = 115200
    log_path = OUT_DIR / "uart_a8_capture.txt"
    print(f"listening {port} @ {baud} (flash board now if needed)...")
    ser = serial.Serial(port, baud, timeout=0.2)
    ser.reset_input_buffer()
    chunks: list[bytes] = []
    t0 = time.time()
    while time.time() - t0 < 180.0:
        d = ser.read(4096)
        if d:
            chunks.append(d)
            sys.stdout.write(d.decode("utf-8", "replace"))
            sys.stdout.flush()
            text = b"".join(chunks).decode("utf-8", "replace")
            if "END_A8 golden" in text and (
                "PASS: font_vec P2" in text
                or "PASS: font_vec P1" in text
                or "FAIL:" in text
            ):
                time.sleep(0.3)
                d = ser.read(8192)
                if d:
                    chunks.append(d)
                break
    ser.close()
    text = b"".join(chunks).decode("utf-8", "replace")
    log_path.write_text(text, encoding="utf-8")
    print(f"\nsaved log {log_path}")

    dumps = parse_dumps(text)
    if not dumps:
        print("no BEGIN_A8 dumps found")
        return 1
    for name, (w, h, data) in dumps.items():
        raw = OUT_DIR / f"p2c_render_{name}.png"
        big = OUT_DIR / f"p2c_render_{name}_x16.png"
        a8_to_rgb_png(raw, w, h, data, scale=1)
        a8_to_rgb_png(big, w, h, data, scale=16)
        (OUT_DIR / f"p2c_render_{name}.a8").write_bytes(data)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
