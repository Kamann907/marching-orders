#!/usr/bin/env python3
"""How dangerous every quest objective is: the level of what you kill for it, and the hostile creatures that stand around it (from QuestieDB,
GPL-3.0: every creature players have seen on Forever, with its level and its spots). Written into Data/Quests.lua and Data/QuestsHorde.lua
as ns.Danger = { [quest] = "43 4x43 ..." }, one word an objective: "41" the level of what you're after (41e: elite), "4x43" four of level 43
within 25 yards, "41+2x40" both, "-" nothing.   (Dec 23: three deaths at "check the cage", which the loop took for 22 seconds of work.)

    python3 -I tools/gen_danger.py /path/to/QuestieDB
"""
import collections, os, re, statistics, subprocess, sys
QDB = sys.argv[1]
TOOLS = os.path.dirname(os.path.abspath(__file__)); REPO = os.path.dirname(TOOLS)
sys.argv = ["gen_quests.py", QDB, os.devnull, "Alliance"]
src = open(os.path.join(TOOLS, "gen_quests.py"), encoding="utf-8").read()
src = src[:src.index("# --- places")].replace('"spawns", "friendlyToFaction"}', '"spawns", "friendlyToFaction", "factionID", "waypoints"}')
exec(compile(src, "gen_quests.py", "exec"))  # npcs, area2map
gold = open(os.path.join(TOOLS, "gen_gold.py"), encoding="utf-8").read()
exec(gold[gold.index("BOUNDS = {"):gold.index("\n}\n", gold.index("BOUNDS = {")) + 3])
NEAR, CELL = 25, 50
CALM = {7, 15, 31, 35, 188, 189, 190}  # factions that leave you alone


def num(v): return isinstance(v, (int, float))
def world(m, x, y):  # 0-1 on a map -> north, west (a map stays on its own)
    left, right, top, bottom = BOUNDS[m]
    return top + (bottom - top) * y, left + (right - left) * x


# every hostile creature: on its map's part of the world, in a grid. Where: the two sides see each other's people as hostile.
EAST = {1416, 1417, 1418, 1419, 1420, 1421, 1422, 1423, 1424, 1425, 1426, 1427, 1428, 1429, 1430, 1431, 1432, 1433, 1434, 1435, 1436, 1437, 1453, 1455, 1458, 2548}
LAND = {m: (0 if m in EAST else m if m in (2521, 2652) else 1) for m in BOUNDS}
level, elite, friend = {}, {}, {}
grid = {"Alliance": collections.defaultdict(list), "Horde": collections.defaultdict(list)}
once = set()
for i, v in npcs.items():
    lo = v.get("minLevel") or 0; hi = v.get("maxLevel") or lo
    if not (num(lo) and num(hi)): continue
    level[i] = hi; elite[i] = num(v.get("rank")) and v["rank"] in (1, 2, 3)
    side = friend[i] = v.get("friendlyToFaction") or ""
    if hi < 4 or v.get("factionID") in CALM or side == "AH": continue
    for z, p in (v.get("spawns") or {}).items():
        m = area2map.get(z) if isinstance(z, int) else None
        if m not in BOUNDS or not isinstance(p, dict): continue
        for q in p.values():
            if not isinstance(q, dict) or not num(q.get(1)) or not num(q.get(2)) or q[1] <= 0: continue
            X, Y = world(m, q[1] / 100, q[2] / 100)
            key = (i, LAND[m], round(X / 20), round(Y / 20))
            if key in once: continue
            once.add(key)
            for s in ("Alliance", "Horde"):
                if side != s[0]: grid[s][LAND[m], int(X // CELL), int(Y // CELL)].append((X, Y, hi, i, bool(elite[i])))

# who walks a round: how far apart the ends of it are, in yards
walks = {}
for i, v in npcs.items():
    far = 0
    for z, ways in (v.get("waypoints") or {}).items():
        m = area2map.get(z) if isinstance(z, int) else None
        if m not in BOUNDS or not isinstance(ways, dict): continue
        pts = []
        def Dig(t):
            if isinstance(t, dict):
                if num(t.get(1)) and num(t.get(2)): pts.append(world(m, t[1] / 100, t[2] / 100))
                else:
                    for u in t.values(): Dig(u)
        Dig(ways)
        if len(pts) > 1:
            xs, ys = [q[0] for q in pts], [q[1] for q in pts]
            far = max(far, ((max(xs) - min(xs)) ** 2 + (max(ys) - min(ys)) ** 2) ** 0.5)
    if far >= 40: walks[i] = round(far)

for side, name in (("Alliance", "Quests.lua"), ("Horde", "QuestsHorde.lua")):
    text = subprocess.run(["lua5.1", os.path.join(TOOLS, "danger_parts.lua"), side, REPO], capture_output=True, text=True, check=True).stdout
    out = collections.defaultdict(list); some = 0
    for line in text.splitlines():
        id_, n, kind, who, at = line.split("\t")
        who = [int(w) for w in who.split(",") if w]
        word = ""
        who = [w for w in who if side[0] not in (friend.get(w) or "")]  # (somebody of your own you only talk to)
        lv = sorted(level[w] for w in who if w in level)
        if lv: word = "%d%s" % (lv[(len(lv) - 1) // 2], "e" if sum(elite.get(w, False) for w in who) * 2 > len(who) else "")
        around = []
        for p in at.split(";"):
            if not p: continue
            m, x, y = p.split(","); m = int(m)
            if m not in BOUNDS: continue
            X, Y = world(m, float(x), float(y)); got = []
            for a in (-1, 0, 1):
                for b in (-1, 0, 1):
                    for (u, v, hi, i, e) in grid[side].get((LAND[m], int(X // CELL) + a, int(Y // CELL) + b), ()):
                        if i not in who and (u - X) ** 2 + (v - Y) ** 2 <= NEAR * NEAR: got.append(hi + (3 if e else 0))
            got.sort(); around.append((len(got), got[(len(got) * 3) // 4] if got else 0))
        # you go for the easier ones when there are many places: the middle of the calmer half
        around.sort(key=lambda t: t[0] * max(1, t[1])); half = around[:max(1, (len(around) + 1) // 2)]
        c = half[len(half) // 2] if half else (0, 0)
        if c[0]: word += ("+" if word else "") + "%dx%d" % (min(9, c[0]), c[1])
        out[int(id_)].append(word or "-"); some += word != ""
    rows = ["\t[%d]=\"%s\"," % (i, " ".join(w)) for i, w in sorted(out.items()) if any(x != "-" for x in w)]
    path = os.path.join(REPO, "Data", name)
    old = open(path, encoding="utf-8").read()
    folk = set()  # who gives and takes quests: the 8th and 9th field of a quest's line, "name#number"
    for line in re.findall(r'(?m)^\t?\[\d+\]="([^"]*)"', old):
        f = line.split("^")
        for g in f[7:9]: folk |= {int(x) for x in re.findall(r"#(\d+)", g)}
    old = re.sub(r"\n-- danger: .*?-- end of danger\n", "\n", old, flags=re.S).rstrip("\n") + "\n"
    block = ("\n-- danger: tools/gen_danger.py. The level of what each objective wants dead, and who stands around it.\nns.Danger = {\n" + "\n".join(rows) + "\n}\n"
             "-- quest givers who walk a round, and how many yards it is from end to end\nns.Walks = { " + ", ".join("[%d] = %d" % (i, walks[i]) for i in sorted(folk & set(walks))) + " }\n-- end of danger\n")
    open(path, "w", encoding="utf-8").write(old + block)
    print(side, len(rows), "quests,", some, "objectives,", len(block) // 1024, "KB")
