#!/usr/bin/env python3
"""Turns .release/Wayfarer into a zip for other people: the same code without the work notes in its comments. Lines stay where
they are (so a line number in somebody's problem report is the one here), and whatever credits a source or names a license stays.
usage: python3 tools/share.py   (after tools/package.sh) -> .release/Wayfarer-v<version>-share.zip"""
import pathlib, re, shutil, subprocess

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC, OUT = ROOT / ".release/Wayfarer", ROOT / ".release/share/Wayfarer"
KEEP = re.compile(r"github\.com|licen[sc]e|\bGPL|\bMIT\b|copyright|GENERATED|do not edit", re.I)


def strip(code):
    out, i, n = [], 0, len(code)
    while i < n:
        c = code[i]
        if c in "\"'":
            j = i + 1
            while code[j] != c:
                j += 2 if code[j] == "\\" else 1
            out.append(code[i:j + 1])
            i = j + 1
        elif c == "[" and re.match(r"\[=*\[", code[i:i + 12]):
            eq = re.match(r"\[(=*)\[", code[i:i + 12]).group(1)
            j = code.index("]" + eq + "]", i) + len(eq) + 2
            out.append(code[i:j])
            i = j
        elif code.startswith("--", i):
            m = re.match(r"--\[(=*)\[", code[i:i + 14])
            j = code.index("]" + m.group(1) + "]", i) + len(m.group(1)) + 2 if m else (code.find("\n", i) if code.find("\n", i) >= 0 else n)
            text = code[i:j]
            if KEEP.search(text):
                out.append(text)
            else:
                while out and out[-1] and out[-1][-1] in " \t":  # nothing left hanging at the end of the line
                    out[-1] = out[-1][:-1]
                out.append("\n" * text.count("\n"))
            i = j
        else:
            out.append(c)
            i += 1
    return "".join(out)


shutil.rmtree(OUT.parent, ignore_errors=True)
shutil.copytree(SRC, OUT)
for f in OUT.rglob("*.lua"):
    old = f.read_text(encoding="utf-8")
    new = strip(old)
    assert new.count("\n") == old.count("\n"), f
    f.write_text(new, encoding="utf-8")
version = re.search(r"^## Version: *(\S+)", (OUT / "Wayfarer.toc").read_text(), re.M).group(1)
target = ROOT / f".release/Wayfarer-v{version}-share.zip"
target.unlink(missing_ok=True)
subprocess.run(["zip", "-qr", str(target), "Wayfarer"], cwd=OUT.parent, check=True)
print("Built", target.name, target.stat().st_size, "bytes")
