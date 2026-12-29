#!/usr/bin/env python3
"""Lists every quest in the data that lacks something the planner needs: python3 -I tools/gaps.py > research/gaps.tsv
Columns: id, name, level, level needed, side (A, H or AH), what is missing (giver, handin, objective, xp)."""
import re, sys, os
here = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Data")
def load(name):
    out = {}
    for line in open(os.path.join(here, name), encoding="utf-8"):
        m = re.match(r'\[(\d+)\]="(.*)",?\s*$', line)
        if m:
            v = m.group(2).split("^")
            if len(v) > 8 and v[1].lstrip("-").isdigit(): out[int(m.group(1))] = v
    return out
A, H = load("Quests.lua"), load("QuestsHorde.lua")
rows = []
for i in set(A) | set(H):
    v = A.get(i) or H[i]
    miss = []
    if "n" in v[4]: miss.append("giver")
    if not re.match(r"\d+,", v[8]): miss.append("handin")
    if any(p[:2] in ("k:", "i:", "o:") and not re.search(r"\d+,\d+,\d+", p) for p in (v[9] if len(v) > 9 else "").split(";")): miss.append("objective")
    if "g" in v[4]: miss.append("xp")
    if miss: rows.append((int(v[1]), i, v[0], v[2], ("A" if i in A else "") + ("H" if i in H else ""), ",".join(miss)))
print("id\tname\tlevel\tneeds\tside\tmissing")
for lv, i, n, need, side, miss in sorted(rows): print(f"{i}\t{n}\t{lv}\t{need}\t{side}\t{miss}")
