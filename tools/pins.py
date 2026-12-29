#!/usr/bin/env python3
"""The map pins (Dec 28: "I still hate the map pins we have, they look not Fable quality"): our own badges instead of the game's stock icons.
python3 tools/pins.py      writes Media/Pin.tga (a stop that comes later), Media/PinNow.tga (the stop the arrow is on), Media/PinGlow.tga (its
                           halo, which pulses), Media/PinGet.tga, PinHand.tga and PinDo.tga (what's done there: pick up, hand in, an objective)
                           and Media/Dot.tga (a place of what you're after, and the dots of the way: white, tinted in the game)."""
import pathlib, struct, subprocess, zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
DEFS = '''<defs>
<linearGradient id="gold" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff0b8"/><stop offset="0.45" stop-color="#f5bd45"/><stop offset="1" stop-color="#9a5f14"/></linearGradient>
<linearGradient id="bronze" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#f3dfa6"/><stop offset="0.5" stop-color="#cfa24a"/><stop offset="1" stop-color="#7a561a"/></linearGradient>
<radialGradient id="night" cx="0.5" cy="0.36" r="0.75"><stop offset="0" stop-color="#34424f"/><stop offset="0.6" stop-color="#161e27"/><stop offset="1" stop-color="#090c11"/></radialGradient>
<radialGradient id="warm" cx="0.5" cy="0.36" r="0.75"><stop offset="0" stop-color="#5a4a2c"/><stop offset="0.6" stop-color="#2a2010"/><stop offset="1" stop-color="#120d05"/></radialGradient>
<radialGradient id="halo" cx="0.5" cy="0.5" r="0.5"><stop offset="0.52" stop-color="#ffd76a" stop-opacity="0"/><stop offset="0.66" stop-color="#ffd76a" stop-opacity="0.85"/><stop offset="1" stop-color="#ffb020" stop-opacity="0"/></radialGradient>
<filter id="soft" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="2.2"/></filter>
</defs>'''


def badge(rim, face, light):
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">{DEFS}
<circle cx="32" cy="34.5" r="23" fill="#000" opacity="0.6" filter="url(#soft)"/>
<circle cx="32" cy="32" r="24" fill="#120b03"/>
<circle cx="32" cy="32" r="22" fill="url(#{rim})"/>
<circle cx="32" cy="32" r="17.5" fill="#120b03"/>
<circle cx="32" cy="32" r="16" fill="url(#{face})"/>
<path d="M19.5,26 A14,14 0 0 1 44.5,26 A20,20 0 0 0 19.5,26 Z" fill="#fff" opacity="{light}"/>
</svg>'''


def mark(shape):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">{DEFS}{shape}</svg>'


# what's done at a stop: a mark of its own on the badge, in the game's own words for it (! and ?), and a reticle for an objective
GET = mark('<g stroke="#120b03" stroke-width="3.5" stroke-linejoin="round" paint-order="stroke" fill="url(#gold)"><path d="M27.6,14 L36.4,14 L34.6,37 L29.4,37 Z"/><circle cx="32" cy="46" r="4.6"/></g>')
HAND = mark('<g stroke="#120b03" stroke-width="3.5" stroke-linejoin="round" paint-order="stroke" fill="url(#gold)">'
            '<path d="M21.5,24.5 C21.5,17 26,13 32.4,13 C38.8,13 43,17 43,23 C43,27.6 40.6,30 37.6,32.4 C35.6,34 35,35.2 35,38.4 L28.8,38.4 C28.8,33.6 30,31.6 32.8,29.4 C35.2,27.5 36.4,26.2 36.4,23.6 C36.4,21 34.8,19.3 32.2,19.3 C29.6,19.3 28,21.2 27.8,24.5 Z"/>'
            '<circle cx="31.9" cy="46.6" r="4.5"/></g>')
DO = mark('<g fill="none" stroke="#120b03" stroke-width="7.5" stroke-linecap="round"><circle cx="32" cy="32" r="9.5"/><path d="M32,15 L32,23 M32,41 L32,49 M15,32 L23,32 M41,32 L49,32"/></g>'
          '<g fill="none" stroke="url(#gold)" stroke-width="4" stroke-linecap="round"><circle cx="32" cy="32" r="9.5"/><path d="M32,15 L32,23 M32,41 L32,49 M15,32 L23,32 M41,32 L49,32"/></g>'
          '<circle cx="32" cy="32" r="2.6" fill="#fff0b8"/>')
GLOW = mark('<circle cx="32" cy="32" r="32" fill="url(#halo)"/>')
DOT = mark('<circle cx="32" cy="34" r="17" fill="#000" opacity="0.55" filter="url(#soft)"/><circle cx="32" cy="32" r="18" fill="#0a0a0a"/><circle cx="32" cy="32" r="13.5" fill="#fff"/>'
           '<circle cx="28" cy="27.5" r="5" fill="#fff" opacity="0.0"/>')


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


# The arrow on your screen (UI/Arrow.lua): points up, turned and tinted in the game (gold on the way, green when you're there, blue for the way
# to your body), so it's drawn in light grays: two faces with a ridge down the middle, a dark rim and a soft shadow.

ARROW = mark('<defs><linearGradient id="lit" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ffffff"/><stop offset="1" stop-color="#d9d9d9"/></linearGradient>'
             '<linearGradient id="shade" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#b9b9b9"/><stop offset="1" stop-color="#7d7d7d"/></linearGradient></defs>'
             '<path d="M32,5 L55,54 L32,43 L9,54 Z" fill="#000" opacity="0.55" transform="translate(0,2.5)" filter="url(#soft)"/>'
             '<path d="M32,5 L55,54 L32,43 L9,54 Z" fill="#0d0d0d" stroke="#0d0d0d" stroke-width="5" stroke-linejoin="round"/>'
             '<path d="M32,6.5 L32,42 L10.5,52.5 Z" fill="url(#lit)"/><path d="M32,6.5 L53.5,52.5 L32,42 Z" fill="url(#shade)"/>'
             '<path d="M32,6.5 L32,42" stroke="#ffffff" stroke-width="1.2" opacity="0.9"/>'
             '<path d="M32,8 L13,50.5 L16.5,49 L32,14 Z" fill="#ffffff" opacity="0.55"/>')

ALL = {"Arrow": ARROW, "Pin": badge("bronze", "night", 0.10), "PinNow": badge("gold", "warm", 0.16), "PinGlow": GLOW, "PinGet": GET, "PinHand": HAND, "PinDo": DO, "Dot": DOT}
if __name__ == "__main__":
    import sys
    for name, svg in ALL.items():
        tga(svg, 128 if name == "Arrow" else 32 if name == "Dot" else 64, ROOT / "Media" / (name + ".tga"))
        if len(sys.argv) > 1:   # (a folder: the same as PNG, large, to look at)
            subprocess.run(["rsvg-convert", "-w", "256", "-o", str(pathlib.Path(sys.argv[1]) / (name + ".png"))], input=svg.encode(), check=True)
