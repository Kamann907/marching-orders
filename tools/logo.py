#!/usr/bin/env python3
"""The logo: a war banner in both sides' colors, two rank stripes and, on top, the arrow that leads on: up, like your level.
python3 tools/logo.py      writes docs/logo.svg and docs/logo.png (the page on CurseForge), Media/Logo.tga (the banner alone, for the
                           welcome window and the addon list) and Media/Button.tga (round, for the minimap)"""
import pathlib, struct, subprocess, zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
CLOTH = "M112,96 L400,96 L400,420 Q400,432 390,438 L256,376 L122,438 Q112,432 112,420 Z"
def stripe(y, t=42, w=104, rise=56):  # a chevron pointing up, its tip at y
    return f"M256,{y} L{256 + w},{y + rise} L{256 + w},{y + rise + t} L256,{y + t} L{256 - w},{y + rise + t} L{256 - w},{y + rise} Z"
ARROW = "M256,126 L312,240 L256,213 L200,240 Z"
PAGE = f'''<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">
<defs>
<radialGradient id="night" cx="0.5" cy="0.4" r="0.78"><stop offset="0" stop-color="#4b5a63"/><stop offset="0.55" stop-color="#1c262d"/><stop offset="1" stop-color="#0a0f13"/></radialGradient>
<linearGradient id="gold" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffe89c"/><stop offset="0.5" stop-color="#f3b83f"/><stop offset="1" stop-color="#a86a1a"/></linearGradient>
<linearGradient id="wood" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#8a5a2c"/><stop offset="0.45" stop-color="#5d3816"/><stop offset="1" stop-color="#2c1807"/></linearGradient>
<linearGradient id="blue" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#2f6fb3"/><stop offset="1" stop-color="#143a69"/></linearGradient>
<linearGradient id="red" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#c0392b"/><stop offset="1" stop-color="#6e1610"/></linearGradient>
<linearGradient id="fold" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#000" stop-opacity="0.34"/><stop offset="0.16" stop-color="#fff" stop-opacity="0.12"/><stop offset="0.36" stop-color="#000" stop-opacity="0.12"/><stop offset="0.5" stop-color="#fff" stop-opacity="0.08"/><stop offset="0.68" stop-color="#000" stop-opacity="0.14"/><stop offset="0.86" stop-color="#fff" stop-opacity="0.10"/><stop offset="1" stop-color="#000" stop-opacity="0.36"/></linearGradient>
<clipPath id="cloth"><path d="{CLOTH}"/></clipPath>
<filter id="soft" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="10"/></filter>
</defs>
<rect width="512" height="512" rx="92" fill="url(#night)"/>
<path d="{CLOTH}" fill="#000" opacity="0.65" transform="translate(0,16)" filter="url(#soft)"/>
<path d="{CLOTH}" fill="none" stroke="#1d1006" stroke-width="30" stroke-linejoin="round"/>
<g clip-path="url(#cloth)">
<rect x="100" y="80" width="156" height="380" fill="url(#blue)"/><rect x="256" y="80" width="156" height="380" fill="url(#red)"/>
<rect x="100" y="80" width="312" height="380" fill="url(#fold)"/>
</g>
<path d="{CLOTH}" fill="none" stroke="url(#gold)" stroke-width="16" stroke-linejoin="round"/>
<g stroke="#241303" stroke-width="16" stroke-linejoin="round"><path d="{stripe(300)}" fill="#241303"/><path d="{stripe(236)}" fill="#241303"/></g>
<path d="{stripe(300)}" fill="#f7ead0"/><path d="{stripe(236)}" fill="#f7ead0"/>
<path d="{ARROW}" fill="#241303" stroke="#241303" stroke-width="22" stroke-linejoin="round"/>
<path d="{ARROW}" fill="url(#gold)"/><path d="M256,126 L256,213 L200,240 Z" fill="#fff" opacity="0.28"/>
<rect x="62" y="66" width="388" height="30" rx="15" fill="url(#wood)" stroke="#1d1006" stroke-width="7"/>
<circle cx="62" cy="81" r="25" fill="url(#gold)" stroke="#1d1006" stroke-width="7"/><circle cx="450" cy="81" r="25" fill="url(#gold)" stroke="#1d1006" stroke-width="7"/>
</svg>'''

# the banner alone: without the tile and its shadow, as large as the picture allows
TILE = '<rect width="512" height="512" rx="92" fill="url(#night)"/>'
SHADOW = f'<path d="{CLOTH}" fill="#000" opacity="0.65" transform="translate(0,16)" filter="url(#soft)"/>'
assert PAGE.count(TILE) == PAGE.count(SHADOW) == 1
BANNER = PAGE.replace(TILE, "").replace(SHADOW, "").replace('viewBox="0 0 512 512"', 'viewBox="28 24 456 456"')

# round, for a button of 20 pixels: the two colors, the arrow and one stripe
DEFS = PAGE[PAGE.index("<defs>"):PAGE.index("</defs>") + 7]
TIP = "M50,9 L75,58 L50,46 L25,58 Z"
BAR = "M50,55 L79,71 L79,86 L50,70 L21,86 L21,71 Z"
ROUND = f'''<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" viewBox="0 0 100 100">
{DEFS}<clipPath id="disc"><circle cx="50" cy="50" r="50"/></clipPath>
<g clip-path="url(#disc)"><rect width="50" height="100" fill="url(#blue)"/><rect x="50" width="50" height="100" fill="url(#red)"/></g>
<path d="{BAR}" fill="#f7ead0" stroke="#241303" stroke-width="7" stroke-linejoin="round" paint-order="stroke"/>
<path d="{TIP}" fill="#241303" stroke="#241303" stroke-width="9" stroke-linejoin="round"/><path d="{TIP}" fill="url(#gold)"/>
</svg>'''


def pixels(svg, size):
    """The drawing as rows of RGBA."""
    png = subprocess.run(["rsvg-convert", "-w", str(size), "-h", str(size)], input=svg.encode(), stdout=subprocess.PIPE, check=True).stdout
    at, data = 8, b""
    while at < len(png):
        n, kind = struct.unpack(">I4s", png[at:at + 8])
        if kind == b"IHDR":
            assert png[at + 16:at + 18] == bytes((8, 6))   # 8 bits, RGBA
        data += png[at + 8:at + 8 + n] if kind == b"IDAT" else b""
        at += 12 + n
    raw, step, rows, up = zlib.decompress(data), size * 4, [], bytes(size * 4)
    for y in range(size):
        how, line = raw[y * (step + 1)], bytearray(raw[y * (step + 1) + 1:(y + 1) * (step + 1)])
        for i in range(step):
            a, b, c = line[i - 4] if i >= 4 else 0, up[i], up[i - 4] if i >= 4 else 0
            near = min((abs(b - c), 0, a), (abs(a - c), 1, b), (abs(a + b - 2 * c), 2, c))[2]
            line[i] = (line[i] + (0, a, b, (a + b) // 2, near)[how]) & 255
        up = bytes(line)
        rows.append(up)
    return rows


def tga(svg, size, path):
    """The kind of picture the game reads: BGRA, the lowest row first."""
    out = bytearray(struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 8))
    for row in reversed(pixels(svg, size)):
        for i in range(0, len(row), 4):
            out += bytes((row[i + 2], row[i + 1], row[i], row[i + 3]))
    path.write_bytes(bytes(out) + bytes(8) + b"TRUEVISION-XFILE.\0")


(ROOT / "docs/logo.svg").write_text(PAGE + "\n")
subprocess.run(["rsvg-convert", "-w", "512", str(ROOT / "docs/logo.svg"), "-o", str(ROOT / "docs/logo.png")], check=True)
tga(BANNER, 128, ROOT / "Media/Logo.tga")
tga(ROUND, 64, ROOT / "Media/Button.tga")
