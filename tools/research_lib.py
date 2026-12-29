"""Shared by tools/research.py: reads the findings and the quest lines as plain data."""
import collections
import glob
import os
import re

HERE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
FIND = os.path.join(HERE, "research", "findings")


def rows(name):
    out = []
    with open(os.path.join(FIND, name + ".tsv"), encoding="utf-8") as f:
        next(f)
        for n, line in enumerate(f, 2):
            if line.strip():
                p = line.rstrip("\n").split("\t") + [""] * 8
                out.append(dict(file=name, line=n, kind=p[0], id=p[1], name=p[2], field=p[3], value=p[4], sure=p[7]))
    return out


def files():
    return sorted(os.path.basename(p)[:-4] for p in glob.glob(os.path.join(FIND, "*.tsv")))


def quests(name):
    out = {}
    for line in open(os.path.join(HERE, "Data", name), encoding="utf-8"):
        m = re.match(r'\[(\d+)\]="(.*)",?\s*$', line)
        if m:
            v = m.group(2).split("^")
            if len(v) > 8 and v[1].lstrip("-").isdigit():
                out[int(m.group(1))] = v + [""] * (18 - len(v))
    return out


class Q:
    """One quest line, by name."""
    F = "name level min xp flags races classes giver taker parts any all excl next parent lead door needs".split()

    def __init__(self, v):
        for k, x in zip(self.F, v):
            setattr(self, k, x)

    def plist(self):
        out = []
        for p in self.parts.split(";") if self.parts else []:
            b = p.split(":") + [""] * 5
            m = re.match(r"^(\d+)~?(\d*)\*?(\d*)(!?)$", b[1])
            out.append(dict(kind=b[0], work=int(m[1]) if m else 1, fights=int(m[2]) if m and m[2] else None, seats=int(m[3]) if m and m[3] else None, one=bool(m and m[4]), name=b[2], spots=b[3], mob=b[4], raw=p))
        return out
