from pathlib import Path

p = Path(r"C:\Users\EDY\Documents\openproj001\vg\vg_font\zephyr_apps\font_vec_probe\src\Roboto-Regular.ttf")
b = p.read_bytes()
out = Path(r"C:\Users\EDY\Documents\openproj001\vg\vg_font\zephyr_apps\font_vec_probe\src\roboto_regular_ttf.c")
h = Path(r"C:\Users\EDY\Documents\openproj001\vg\vg_font\zephyr_apps\font_vec_probe\src\roboto_regular_ttf.h")
h.write_text(
    "#pragma once\n"
    "#include <stddef.h>\n"
    "#include <stdint.h>\n"
    "extern const uint8_t roboto_regular_ttf[];\n"
    "extern const size_t roboto_regular_ttf_size;\n"
)
parts = ['#include "roboto_regular_ttf.h"\n', "const uint8_t roboto_regular_ttf[] = {\n"]
for i in range(0, len(b), 16):
    chunk = b[i : i + 16]
    parts.append("  " + ", ".join(f"0x{x:02x}" for x in chunk) + ",\n")
parts.append("};\n")
parts.append(f"const size_t roboto_regular_ttf_size = {len(b)};\n")
out.write_text("".join(parts))
print("ttf bytes", len(b), "c size", out.stat().st_size)
