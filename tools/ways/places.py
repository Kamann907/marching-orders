#!/usr/bin/env python3
"""What the walking map's baker needs besides the ground: the places Wayfarer sends you to, hostile creatures and town folk (from
QuestieDB, GPL-3.0) and the heights creatures stand at where floors lie on top of each other (from Shortest Path Forever's
Data/Heights.lua, GPL-3.0-or-later, made from classic-db), with those of ore and herbs (classic-db itself, GPL-3.0). Everything is
read as data; nothing downloaded is run.

    python3 -I tools/ways/places.py /path/to/QuestieDB /path/to/shortest-path-forever <out folder> /path/to/classic.sql.gz
"""
import collections, gzip, os, re, subprocess, sys
QDB, SPF, FOLDER, CDB = sys.argv[1:5]
HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(HERE)
sys.argv = ["gen_quests.py", QDB, os.devnull, "Alliance"]
src = open(os.path.join(TOOLS, "gen_quests.py"), encoding="utf-8").read()
src = src[:src.index("# --- places")].replace('"spawns", "friendlyToFaction"}', '"spawns", "friendlyToFaction", "factionID"}')
exec(compile(src, "gen_quests.py", "exec"))  # npcs, area2map
gold = open(os.path.join(TOOLS, "gen_gold.py"), encoding="utf-8").read()
exec(gold[gold.index("BOUNDS = {"):gold.index("\n}\n", gold.index("BOUNDS = {")) + 3])
for m in (2521, 2652):  # not known well enough yet: these two only get the ground itself
    BOUNDS.pop(m)
EAST = {1416, 1417, 1418, 1419, 1420, 1421, 1422, 1423, 1424, 1425, 1426, 1427, 1428, 1429, 1430, 1431, 1432, 1433, 1434, 1435, 1436, 1437, 1453, 1455, 1458, 2548}


def world(m, x, y):  # 0-1 on a map -> continent, north, west
    left, right, top, bottom = BOUNDS[m]
    return (0 if m in EAST else 1), top + (bottom - top) * y, left + (right - left) * x


def num(v):
    return isinstance(v, (int, float))


seeds = set()
for side in ("Alliance", "Horde"):
    text = subprocess.run(["lua5.1", os.path.join(HERE, "places.lua"), side, os.path.dirname(TOOLS)], capture_output=True, text=True, check=True).stdout
    for line in text.splitlines():
        m, x, y, r = line.split()
        if int(m) in BOUNDS:
            c, X, Y = world(int(m), float(x), float(y))
            seeds.add((int(r), c, round(X, 1), round(Y, 1), int(m), x, y))
with open(FOLDER + "/seeds.txt", "w") as f:
    for r, c, X, Y, m, x, y in sorted(seeds):
        f.write(f"{c} {X} {Y} {r} {m} {x} {y}\n")

CALM = {7, 15, 31, 35, 188, 189, 190}  # factions that leave you alone
mobs, towns, once = [], [], set()
for i, v in npcs.items():
    side, lo = v.get("friendlyToFaction") or "", v.get("minLevel") or 0
    hi = v.get("maxLevel") or lo
    if not (num(lo) and num(hi)):
        continue
    for z, p in (v.get("spawns") or {}).items():
        m = area2map.get(z) if isinstance(z, int) else None
        if m not in BOUNDS or not isinstance(p, dict):
            continue
        for q in p.values():
            if not isinstance(q, dict) or not num(q.get(1)) or not num(q.get(2)) or q[1] <= 0:
                continue
            c, X, Y = world(m, q[1] / 100, q[2] / 100)
            if side in ("A", "H"):
                towns.append((c, X, Y, side, lo))
            elif side == "AH" and lo >= 20:
                towns.append((c, X, Y, "N", lo))
            elif side == "" and v.get("factionID") not in CALM and hi >= 4 and lo <= 63:
                key = (i, c, round(X / 20), round(Y / 20))  # one creature seen many times in one spot counts once
                if key not in once:
                    once.add(key)
                    mobs.append((c, X, Y, hi, v.get("rank") if num(v.get("rank")) else 0))
open(FOLDER + "/mobs.txt", "w").writelines("%d %.1f %.1f %d %d\n" % t for t in mobs)
open(FOLDER + "/towns.txt", "w").writelines("%d %.1f %.1f %s %d\n" % t for t in towns)

heights, cur = [], None
for line in open(SPF + "/Data/Heights.lua", encoding="utf-8"):
    m = re.match(r"\s*\[(\d+)\] = \{\s*$", line)
    if m:
        cur = int(m.group(1))
        continue
    m = re.match(r'\s*\[(\d+)\] = "([^"]*)"', line)
    if m and cur is not None:
        v = list(map(int, m.group(2).split()))
        heights += [(cur, v[k], v[k + 1], v[k + 2]) for k in range(0, len(v) - 2, 3)]


def rows(sql):  # "(1,'a\\'b',2),(...)" -> lists of strings
    row, val, quoted, i = None, "", False, 0
    while i < len(sql):
        c = sql[i]
        if quoted:
            if c == "\\" or c == "'" and sql[i + 1:i + 2] == "'":
                val, i = val + sql[i + 1], i + 1
            elif c == "'":
                quoted = False
            else:
                val += c
        elif row is None:
            if c == "(":
                row, val = [], ""
        elif c == "'":
            quoted = True
        elif c in ",)":
            row.append(val)
            val = ""
            if c == ")":
                yield row
                row = None
        else:
            val += c
        i += 1


GATHER = re.compile(r"(Vein|Deposit|Lode)$|^(Silverleaf|Peacebloom|Earthroot|Mageroyal|Briarthorn|Stranglekelp|Bruiseweed|Wild Steelbloom|Grave Moss|Kingsblood|Liferoot|Fadeleaf|Goldthorn"
                    r"|Khadgar's Whisker|Wintersbite|Firebloom|Purple Lotus|Arthas' Tears|Sungrass|Blindweed|Ghost Mushroom|Gromsblood|Golden Sansam|Dreamfoil|Mountain Silversage|Plaguebloom|Icecap|Black Lotus)$")
ids, stands, table = set(), [], None
with gzip.open(CDB, "rt", encoding="utf-8", errors="replace") as dump:
    for line in dump:
        m = re.match(r"INSERT INTO `(\w+)`", line)
        if m:
            table = m.group(1)
        if table == "gameobject_template":
            ids |= {r[0] for r in rows(line[line.index("VALUES") + 6:] if m else line) if GATHER.search(r[3])}
        elif table == "gameobject":
            stands += [r[1:7] for r in rows(line[line.index("VALUES") + 6:] if m else line) if r[2] in ("0", "1")]
        if line.rstrip().endswith(";"):
            table = None
ore = [(int(r[1]), round(float(r[3])), round(float(r[4])), round(float(r[5]))) for r in stands if r[0] in ids]
heights += ore
open(FOLDER + "/heights.txt", "w").writelines("%d %d %d %d\n" % h for h in heights)
print(len(seeds), "places,", len(mobs), "hostile spots,", len(towns), "town folk,", len(heights), "heights,", len(ore), "of them ore and herbs")
