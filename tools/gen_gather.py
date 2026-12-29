#!/usr/bin/env python3
"""Builds Data/GatherRuns.lua: a loop through the ore or herbs of each zone, from the spawn points of every node in the
QuestieDB Forever database (GPL-3.0, github.com/Questie/QuestieDB). Shares its reader with gen_quests.py and its maps with
gen_gold.py. Read as plain data, nothing in it is ever run.

    python3 -I tools/gen_gather.py /path/to/QuestieDB Data/GatherRuns.lua

For each zone and skill step: the nodes you can take there are put together in clusters about 75 yards wide, the best
clusters are kept (more and better nodes first), and joined into the shortest loop.
"""
import collections
import math
import os
import re
import sys

ROOT, OUT = sys.argv[1], sys.argv[2]
here = os.path.dirname(os.path.abspath(__file__))
source = open(os.path.join(here, "gen_quests.py"), encoding="utf-8").read()
exec(compile(source[:source.index("# --- places")], "gen_quests.py", "exec"))
gold = open(os.path.join(here, "gen_gold.py"), encoding="utf-8").read()
exec(gold[gold.index("BOUNDS = {"):gold.index("CLOTH = {")])

# skill needed, the item it gives (Classic's, which Forever kept)
NODES = {
    "Mining": {"Copper Vein": (1, 2770), "Tin Vein": (65, 2771), "Silver Vein": (75, 2775), "Iron Deposit": (125, 2772), "Gold Vein": (155, 2776), "Mithril Deposit": (175, 3858),
               "Truesilver Deposit": (230, 7911), "Dark Iron Deposit": (230, 11370), "Small Thorium Vein": (245, 10620), "Rich Thorium Vein": (275, 10620)},
    "Herbalism": {"Peacebloom": (1, 2447), "Silverleaf": (1, 765), "Earthroot": (15, 2449), "Mageroyal": (50, 785), "Briarthorn": (70, 2450), "Stranglekelp": (85, 3820), "Bruiseweed": (100, 2453),
                  "Wild Steelbloom": (115, 3355), "Grave Moss": (120, 3369), "Kingsblood": (125, 3356), "Liferoot": (150, 3357), "Fadeleaf": (160, 3818), "Goldthorn": (170, 3821),
                  "Khadgar's Whisker": (185, 3358), "Wintersbite": (195, 3819), "Firebloom": (205, 4625), "Purple Lotus": (210, 8831), "Arthas' Tears": (220, 8836), "Sungrass": (230, 8838),
                  "Blindweed": (235, 8839), "Ghost Mushroom": (245, 8845), "Gromsblood": (250, 8846), "Golden Sansam": (260, 13464), "Dreamfoil": (270, 13463), "Mountain Silversage": (280, 13465),
                  "Plaguebloom": (285, 13466), "Icecap": (290, 13467)},
}
STEPS = {"Mining": [1, 65, 125, 175, 245, 275], "Herbalism": [1, 70, 125, 170, 230, 270]}
CITIES = {1453, 1454, 1455, 1456, 1457, 1458}


def yards(m, x, y):
    left, right, top, bottom = BOUNDS[m]
    return left + (right - left) * x / 100, top + (bottom - top) * y / 100


found = {k: collections.defaultdict(list) for k in NODES}
for o in objs.values():
    name = (o.get("name") or "").replace("Ooze Covered ", "")
    name = {"Thorium Vein": "Small Thorium Vein"}.get(name, name)
    for prof, table in NODES.items():
        if name not in table:
            continue
        for zone, pts in (o.get("spawns") or {}).items():
            m = area2map.get(zone) if isinstance(zone, int) else None
            if m not in BOUNDS or m in CITIES or not isinstance(pts, dict):
                continue
            for p in pts.values():
                if isinstance(p, dict) and isinstance(p.get(1), (int, float)) and isinstance(p.get(2), (int, float)) and p[1] > 0 and p[2] > 0:
                    found[prof][m].append((*yards(m, p[1], p[2]), p[1], p[2], name))


def loop(points):
    """Shortest way round, by nearest neighbour and then untangling."""
    order = [0]
    left = set(range(1, len(points)))
    while left:
        a = points[order[-1]]
        n = min(left, key=lambda i: (points[i][0] - a[0]) ** 2 + (points[i][1] - a[1]) ** 2)
        order.append(n)
        left.remove(n)

    def d(i, j):
        return math.hypot(points[i][0] - points[j][0], points[i][1] - points[j][1])
    better = True
    while better:
        better = False
        for i in range(1, len(order) - 1):
            for j in range(i + 1, len(order)):
                a, b, c, e = order[i - 1], order[i], order[j], order[(j + 1) % len(order)]
                if d(a, c) + d(b, e) < d(a, b) + d(c, e) - 0.1:
                    order[i:j + 1] = reversed(order[i:j + 1])
                    better = True
    return order, sum(d(order[i], order[(i + 1) % len(order)]) for i in range(len(order)))


rows = []
for prof, zones in found.items():
    for m, nodes in sorted(zones.items()):
        for at, skill in enumerate(STEPS[prof]):
            top = STEPS[prof][at + 1] if at + 1 < len(STEPS[prof]) else 301
            fresh = [n for n in nodes if skill <= NODES[prof][n[4]][0] < top]  # what this step is about
            if len(fresh) < 25:
                continue
            # along the way: what's below it, but still gives skill or gold
            usable = [n for n in nodes if NODES[prof][n[4]][0] < top and NODES[prof][n[4]][0] >= skill - 75]
            cells = collections.defaultdict(list)
            for n in usable:
                cells[(round(n[0] / 75), round(n[1] / 75))].append(n)
            worth = sorted(cells.values(), key=lambda c: (-sum(3 if NODES[prof][n[4]][0] >= skill else 1 for n in c), c[0][0]))[:34]
            points = [(sum(n[0] for n in c) / len(c), sum(n[1] for n in c) / len(c), sum(n[2] for n in c) / len(c), sum(n[3] for n in c) / len(c), len(c)) for c in worth]
            if len(points) < 10:
                continue
            order, length = loop(points)
            if length / len(points) > 330:  # too thin to be a route
                continue
            count = collections.Counter(n[4] for c in worth for n in c)
            total = sum(count.values())
            gives = ", ".join('{ "%s", %d, %d, %d }' % (k, NODES[prof][k][1], NODES[prof][k][0], round(v * 100 / total)) for k, v in count.most_common(5) if v * 100 / total >= 4)
            need = min(NODES[prof][n[4]][0] for n in fresh)
            path = " ".join("%d,%d" % (round(points[i][2] * 10), round(points[i][3] * 10)) for i in order)
            rows.append((prof, need, m, '	{ %d, "%s", %d, %d, %d, { %s }, "%s" },' % (m, prof, need, len(points), round(length), gives, path)))
rows.sort(key=lambda r: (r[0], r[1], r[2]))
with open(OUT, "w", encoding="utf-8", newline="\n") as f:
    f.write("""-- GENERATED by tools/gen_gather.py from QuestieDB's Forever data (GPL-3.0, github.com/Questie/QuestieDB). Do not edit.
-- Loops through a zone's ore or herbs: { map, profession, skill needed, stops, length in yards,
-- { { node, item, skill, share in percent } }, "x,y x,y ..." in tenths of a percent, in walking order }
local _, ns = ...
ns.GatherRuns = {
""" + "\n".join(r[3] for r in rows) + "\n}\n")
print("%d runs, %d bytes" % (len(rows), os.path.getsize(OUT)))
