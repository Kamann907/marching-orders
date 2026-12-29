#!/usr/bin/env python3
"""Builds Data/GoldSpots.lua: where killing things pays best, worked out from the QuestieDB Forever database (GPL-3.0,
github.com/Questie/QuestieDB): every creature's spawn points, level and rank, and its drop table. Shares its reader with
gen_quests.py. The database is read as plain data, nothing in it is ever run.

    python3 -I tools/gen_gold.py /path/to/QuestieDB Data/GoldSpots.lua

A spot is a camp you can clear in a circle without waiting: at least eight normal creatures of one kind within 95 yards,
fewer than two elites near it. For each level and side the best ones are kept, two a zone at most. Prices are only used to
choose what goes in the file; in the game the spots are ranked by your auction house and your own results.
"""
import collections
import math
import os
import re
import sys

ROOT, OUT = sys.argv[1], sys.argv[2]
here = os.path.dirname(os.path.abspath(__file__))
source = open(os.path.join(here, "gen_quests.py"), encoding="utf-8").read()
exec(compile(source[:source.index("# --- places")], "gen_quests.py", "exec"))  # npcs, items, drops, area2map

# Zone maps in world yards: left, right, top, bottom (only for telling how far apart two creatures stand)
BOUNDS = {
    1411: (-1962.5, -7250, 1808.33, -1716.67), 1412: (2479.17, -3675.0, 266.67, -3835.42), 1413: (2622.92, -7510.42, 1612.5, -5143.75),
    1416: (783.333, -2016.67, 1500, -366.667), 1417: (-866.667, -4466.67, -133.333, -2533.33), 1418: (-2079.17, -4566.67, -5889.58, -7547.92),
    1419: (-1241.67, -4591.67, -10566.7, -12800), 1420: (3033.33, -1485.42, 3837.5, 825), 1421: (3450, -750, 1666.67, -1133.33),
    1422: (416.667, -3883.33, 3366.67, 500), 1423: (-2256.25, -6558.33, 3691.67, 825.0), 1424: (1066.67, -2133.33, 400, -1733.33),
    1425: (-1575, -5425, 1466.67, -1100), 1426: (1802.08, -3122.92, -3877.08, -7160.42), 1427: (-322.917, -2554.17, -6100, -7587.5),
    1428: (-266.667, -3195.83, -7031.25, -8983.33), 1429: (1535.42, -1935.42, -7939.58, -10254.2), 1430: (-833.333, -3333.33, -9866.67, -11533.3),
    1431: (833.333, -1866.67, -9716.67, -11516.7), 1432: (-1993.75, -4752.08, -4487.5, -6327.08), 1433: (-1681.25, -3852.08, -8575.0, -10022.92),
    1434: (2220.83, -4160.42, -11168.8, -15422.9), 1435: (-2222.92, -4516.67, -9620.83, -11150), 1436: (3016.67, -483.33, -9400, -11733.3),
    1437: (-389.583, -4525, -2147.92, -4904.17), 1438: (3814.58, -1277.08, 11831.2, 8437.5), 1439: (2941.67, -3608.33, 8333.33, 3966.67),
    1440: (1700, -4066.67, 4672.92, 829.167), 1441: (-433.333, -4833.33, -3966.67, -6900), 1442: (3245.83, -1637.5, 2916.67, -339.583),
    1443: (4233.33, -262.5, 452.083, -2545.83), 1444: (5441.67, -1508.33, -2366.67, -7000), 1445: (-975, -6225, -2033.33, -5533.33),
    1446: (-218.75, -7118.75, -5875, -10475), 1447: (-3277.08, -8347.92, 5341.67, 1960.42), 1448: (1641.67, -4108.33, 7133.33, 3300),
    1449: (533.333, -3166.67, -5966.67, -8433.33), 1450: (-1381.25, -3689.58, 8491.67, 6952.08), 1451: (2537.5, -945.834, -5958.33, -8281.25),
    1452: (-316.667, -7416.67, 8533.33, 3800), 1453: (1722.92, -14.58, -7995.83, -9154.17), 1455: (-713.591, -1504.22, -4569.24, -5096.85),
    1457: (2938.36, 1880.03, 10238.3, 9532.59), 1454: (-3680.6, -5083.21, 2273.88, 1338.46), 1456: (516.667, -527.083, -850, -1545.83),
    1458: (873.193, -86.1824, 1877.94, 1237.84), 2482: (-934, -4392, 6297, 3997), 2521: (-4500, -7500, 6200, 4200),
    2548: (-1892, -6742, -6467, -9700), 2652: (-4600, -7600, -8000, -10000),
}

CLOTH = {2589: 40, 2592: 90, 4306: 300, 4338: 700, 14047: 900}  # what goes to auction for about this much, in copper
LEATHER = {2318: 40, 2319: 110, 4234: 260, 4304: 500, 8170: 900}
EXTRA = {7078: 40000, 7080: 40000, 7067: 6000, 7068: 9000, 7069: 6000, 7070: 5000, 14256: 6000, 20404: 2000}
ELEMENT = {7078, 7080, 7067, 7068, 7069, 7070}
HUMANOID = re.compile(r"\b(Defias|Syndicate|Dalaran|Bloodsail|Southsea|Eastsea|Pirate|Ogre|Boulderfist|Crushridge|Dustbelcher|Mo'grosh|Mosh'Ogg|Gordunni|Dunemaul|Firegut|Deadwind|Splinter Fist|Dreadmaul|Troll|Bloodscalp|Skullsplitter|Witherbark|Vilebranch|Sandfury|Mossflayer|Winterax|Frostmane|Shatterspear|Kobold|Gnoll|Riverpaw|Redridge|Mosshide|Rothide|Rot Hide|Shadowhide|Palemane|Woodpaw|Murloc|Bluegill|Blackfin|Naga|Hatecrest|Stormscale|Wrathtail|Spitelash|Slitherblade|Strashaz|Daggerspine|Kolkar|Galak|Magram|Gelkis|Maraudine|Razormane|Bristleback|Harpy|Witchwing|Windfury|Bloodfury|Rockwing|Northspring|Dustwind|Wormwing|Blackwood|Thistlefur|Foulweald|Gnarlpine|Timbermaw|Blackmaw|Deadwood|Winterfall|Haldarr|Jadefire|Legashi|Dark Iron|Shadowforge|Stonevault|Scarlet|Kurzen|Venture|Wastewander|Twilight|Blackrock|Dragonmaw|Grimtotem|Burning Blade|Lost One|Argus|Searing Blade|Bael'dun|Stonesplinter|Tunnel Rat|Leper|Trogg|Rockjaw|Ravenclaw|Jaedenar|Shadowsworn|Raider|Bandit|Rogue|Thug|Cutpurse|Marauder|Pillager|Looter|Smuggler|Bootlegger|Outcast|Cultist)\b")
SKINNED = re.compile(r"\b(Wolf|Worg|Bear|Boar|Goretusk|Raptor|Lashtail|Razormaw|Scytheclaw|Ravasaur|Bloodfen|Lion|Tiger|Tigress|Panther|Leopard|Lynx|Nightsaber|Frostsaber|Cougar|Crocolisk|Daggermaw|Gorilla|Yeti|Hyena|Kodo|Basilisk|Bat|Duskbat|Plaguebat|Prowler|Snapjaw|Thresher|Threshadon|Diemetradon|Pterrordax|Stegodon|Whelp|Wyrmkin|Dragonspawn|Chimaera|Coyote|Thunder Lizard|Stormsnout|Thunderhead)\b")
NOT_SKINNED = re.compile(r"\b(Hippogryph|Creeper|Spider|Skeletal|Undead|Ghost|Spirit)\b")
GUARDS = re.compile(r"\b(Theramore|Stormwind|Ironforge|Darnassian|Darnassus|Refuge|Silverwing|Astranaar|Hillsbrad|Southshore|Menethil|Lakeshire|Stonard|Orgrimmar|Warsong|Splintertree|Tarren|Kargath|Grom'gol|Hammerfall|Bloodhoof|Thunder Bluff|Undercity|Deathguard|Sentinel|Grunt|Guard|Private|Tortured|Unliving|Nethergarde|Servant of Azora)\b")
SKIP_MAPS = {1430, 1453, 1454, 1455, 1456, 1457, 1458}  # Deadwind Pass (the crypt under Karazhan is locked) and the cities


def yards(m, x, y):
    left, right, top, bottom = BOUNDS[m]
    return left + (right - left) * x / 100, top + (bottom - top) * y / 100


def coins(level):  # copper a normal creature carries, with its vendor trash
    return 0.36 * level * level


def by_level(level, table):
    return list(table)[0 if level < 17 else 1 if level < 27 else 2 if level < (40 if table is CLOTH else 37) else 3 if level < (51 if table is CLOTH else 48) else 4]


with open(os.path.join(here, "skinnable.txt"), encoding="utf-8") as f:
    text = f.read()
CAN_SKIN = {int(i) for line in text.splitlines() if not line.startswith("#") for i in line.split()}
OLD_IDS = int(re.search(r"Ids up to (\d+)", text).group(1))
RIDDEN = re.compile(r"\b(Riding|Swift|Tamed|Captured|Subdued|Spectral|Companion|Guardian|Trigger|Statue)\b")


def skinnable(nid, name):
    if nid <= OLD_IDS:
        return nid in CAN_SKIN
    return bool(SKINNED.search(name)) and not NOT_SKINNED.search(name) and not RIDDEN.search(name)


def creatures(side):
    out = collections.defaultdict(list)
    for nid, n in npcs.items():
        lo, hi = n.get("minLevel"), n.get("maxLevel")
        name = n.get("name") or ""
        if not isinstance(lo, int) or lo > 63 or side in (n.get("friendlyToFaction") or "") or GUARDS.search(name):
            continue
        hi = hi if isinstance(hi, int) and hi < 64 else lo
        level = (lo + hi) / 2
        gives = {i: drops[i][nid] for i in list(CLOTH) + list(EXTRA) if nid in drops.get(i, {}) and drops[i][nid] >= 3}
        kind = None
        if any(i in ELEMENT for i in gives) and not any(i in CLOTH for i in gives):
            kind = "e"
        elif any(i in CLOTH and r >= 8 for i, r in gives.items()) or HUMANOID.search(name):
            kind = "c"
            if not any(i in CLOTH for i in gives):
                gives[by_level(level, CLOTH)] = 35
        elif skinnable(nid, name):
            kind = "b"
            gives[by_level(level, LEATHER)] = 90
        for zone, pts in (n.get("spawns") or {}).items():
            m = area2map.get(zone) if isinstance(zone, int) else None
            if m not in BOUNDS or m in SKIP_MAPS or not isinstance(pts, dict):
                continue
            for p in pts.values():
                if isinstance(p, dict) and isinstance(p.get(1), (int, float)) and isinstance(p.get(2), (int, float)) and p[1] > 0 and p[2] > 0:
                    X, Y = yards(m, p[1], p[2])
                    out[m].append((X, Y, p[1], p[2], name, lo, hi, kind, n.get("rank"), gives, skinnable(nid, name)))
    return out


WORTH = {**CLOTH, **LEATHER, **EXTRA}


def camps(side, kind, reach=95, most=22):
    out = []
    for m, everyone in creatures(side).items():
        mine = [c for c in everyone if c[7] == kind and c[8] in (0, None)]
        found = []
        for c in mine:
            near = [o for o in mine if abs(o[0] - c[0]) < reach and abs(o[1] - c[1]) < reach and math.hypot(o[0] - c[0], o[1] - c[1]) < reach]
            if len(near) < 8:
                continue
            if sum(1 for o in everyone if o[8] in (1, 2, 3) and math.hypot(o[0] - c[0], o[1] - c[1]) < reach) >= 2:
                continue
            near = sorted(near, key=lambda o: math.hypot(o[0] - c[0], o[1] - c[1]))[:most]
            names = collections.Counter(o[4] for o in near)
            top = names.most_common(3)
            lo, hi = min(o[5] for o in near), max(o[6] for o in near)
            if hi - lo > 5 or sum(k for _, k in top) < 0.6 * len(near) or top[0][1] < 4:
                continue
            gives = collections.Counter()
            for o in near:
                for i, r in o[9].items():
                    gives[i] += r / len(near)
            pay = coins((lo + hi) / 2) * (0.3 if kind == "b" else 1) + sum(WORTH[i] * r / 100 for i, r in gives.items())
            fill = min(1, len(near) / 18) ** 0.7
            fresh = sum(1 for o in near if o[8] is None) >= len(near) / 2
            found.append((pay * fill, c, near, lo, hi, top, gives, fresh))
        found.sort(key=lambda f: -f[0])
        kept = []
        for f in found:
            if any(math.hypot(f[1][0] - k[0], f[1][1] - k[1]) < 420 for k in kept):
                continue
            kept.append(f[1])
            near = f[2]
            out.append({"map": m, "x": sum(o[2] for o in near) / len(near), "y": sum(o[3] for o in near) / len(near), "lo": f[3], "hi": f[4], "n": len(near), "score": f[0],
                        "names": [a for a, _ in f[5]], "gives": {i: r for i, r in f[6].items() if r >= 3}, "kind": kind, "new": f[7]})
            if len(kept) >= 8:
                break
    return out


# Where to level Skinning: camps of beasts of about the same level, close together, with little else around. Every level counts,
# because a beast is only orange for 25 points of skill (Core/Gold.lua picks by your exact skill, your level and the trip).
WET = re.compile(r"\b(Crocolisk|Threshadon|Thresher|Threshfin|Snapjaw|Hydra|Frenzy)\b")


def enemies(side):  # where the other side's people stand: a camp next to their town is no place to skin
    out = collections.defaultdict(list)
    for n in npcs.values():
        level = n.get("maxLevel")
        if (n.get("friendlyToFaction") or "") != ("H" if side == "A" else "A") or not isinstance(level, int) or level < 20:
            continue
        for zone, pts in (n.get("spawns") or {}).items():
            m = area2map.get(zone) if isinstance(zone, int) else None
            if m in BOUNDS and isinstance(pts, dict):
                out[m] += [yards(m, p[1], p[2]) for p in pts.values() if isinstance(p, dict) and isinstance(p.get(1), (int, float)) and p[1] > 0]
    return out


def skin_camps(side, reach=130, apart=240):
    out, foes = [], enemies(side)
    for m, everyone in creatures(side).items():
        mine = [c for c in everyone if c[10] and c[8] in (0, None) and c[6] <= 62]
        found = []
        for c in mine:
            level = (c[5] + c[6]) / 2
            near = [o for o in mine if abs(o[0] - c[0]) < reach and abs(o[1] - c[1]) < reach and abs((o[5] + o[6]) / 2 - level) <= 1.6
                    and math.hypot(o[0] - c[0], o[1] - c[1]) < reach]
            if len(near) < 6:
                continue
            around = [o for o in everyone if not o[10] and math.hypot(o[0] - c[0], o[1] - c[1]) < reach]
            if sum(1 for o in around if o[8] in (1, 2, 3) or o[5] >= level + 14) >= 2 or sum(1 for x, y in foes[m] if math.hypot(x - c[0], y - c[1]) < reach + 40) >= 2:
                continue
            others = sum(1 for o in around if o[7] and o[5] >= level - 5)
            if others > 2.5 * len(near):
                continue
            near = sorted(near, key=lambda o: math.hypot(o[0] - c[0], o[1] - c[1]))[:24]
            wet = sum(1 for o in near if WET.search(o[4])) > len(near) / 2
            found.append((len(near) / (1 + 0.3 * others / len(near)) * (0.75 if wet else 1), c, near, others, wet, level))
        found.sort(key=lambda f: (-f[0], f[1][2], f[1][3]))
        kept = []
        for worth, c, near, others, wet, level in found:
            if any(math.hypot(c[0] - k[0], c[1] - k[1]) < apart and abs(level - k[2]) <= 2 for k in kept) or sum(1 for k in kept if abs(level - k[2]) <= 1.5) >= 3:
                continue
            kept.append((c[0], c[1], level))
            mx, my = sum(o[0] for o in near) / len(near), sum(o[1] for o in near) / len(near)
            at = min(near, key=lambda o: math.hypot(o[0] - mx, o[1] - my))  # a place where one really stands
            who = [w for w in collections.Counter((o[4], o[5], o[6]) for o in near).most_common(4) if w[1] > 1]  # (no named ones)
            if sum(k for _, k in who) < 6:
                continue
            out.append({"map": m, "x": at[2], "y": at[3], "n": len(near), "who": who, "others": others, "wet": wet,
                        "new": sum(1 for o in near if o[8] is None) >= len(near) / 2})
    return out


skins = {}
for side in "AH":
    for s in skin_camps(side):
        key = (s["map"], round(s["x"], 1), round(s["y"], 1), s["who"][0][0])
        old = next((k for k in skins if k[0] == key[0] and k[3] == key[3] and abs(k[1] - key[1]) <= 3 and abs(k[2] - key[2]) <= 3), None)
        skins.setdefault(old or key, (s, set()))[1].add(side)
skin_lines = []
for s, sides in sorted(skins.values(), key=lambda r: (r[0]["who"][0][0][1], r[0]["map"], r[0]["x"])):
    who = ", ".join('"%s", %d, %d, %d' % (a.replace('"', "'"), lo, hi, k) for (a, lo, hi), k in s["who"])
    skin_lines.append("	{ %d, %.1f, %.1f, { %s }%s%s%s%s }," % (s["map"], s["x"], s["y"], who, ", others = %d" % s["others"] if s["others"] else "", ", wet = true" if s["wet"] else "",
                      '' if len(sides) == 2 else ', side = "%s"' % ("Alliance" if "A" in sides else "Horde"), ", new = true" if s["new"] else ""))

chosen = {}
for side in "AH":
    for kind, keep in (("c", 6), ("b", 5), ("e", 3)):
        every = camps(side, kind)
        for level in range(14, 61):
            fit = sorted((s for s in every if s["hi"] <= level + 1 and s["lo"] >= level - 7), key=lambda s: -s["score"])
            used, n = collections.Counter(), 0
            for s in fit:
                if used[s["map"]] >= 2 or n >= keep:
                    continue
                used[s["map"]] += 1
                n += 1
                key = (s["map"], s["kind"], round(s["x"]), round(s["y"]))
                old = next((k for k in chosen if k[0] == key[0] and k[1] == key[1] and abs(k[2] - key[2]) <= 2 and abs(k[3] - key[3]) <= 2), None)
                chosen.setdefault(old or key, (s, set()))[1].add(side)

rows = sorted(chosen.values(), key=lambda r: (r[0]["lo"], r[0]["map"], r[0]["x"]))
lines = []
for s, sides in rows:
    gives = ", ".join("%d, %d" % (i, round(r)) for i, r in sorted(s["gives"].items(), key=lambda g: -g[1])[:4])
    names = ", ".join(s["names"]).replace('"', "'")
    lines.append('	{ %d, %.1f, %.1f, %d, %d, %d, "%s", "%s", { %s }%s%s },' % (s["map"], s["x"], s["y"], s["lo"], s["hi"], s["n"], s["kind"], names, gives,
                 '' if len(sides) == 2 else ', side = "%s"' % ("Alliance" if "A" in sides else "Horde"), ", new = true" if s["new"] else ""))
with open(OUT, "w", encoding="utf-8", newline="\n") as f:
    f.write("""-- GENERATED by tools/gen_gold.py from QuestieDB's Forever data (GPL-3.0, github.com/Questie/QuestieDB). Do not edit.
-- Camps worth clearing in circles for gold: { map, x, y, lowest level, highest level, how many stand there,
-- "c" cloth and coins | "b" leather | "e" elementals, "who", { item, chance in percent, ... }, side =, new = only seen on Forever }
local _, ns = ...
ns.GoldSpots = {
""" + "\n".join(lines) + """
}

-- Camps of beasts for leveling Skinning: { map, x, y, { "who", lowest level, highest level, how many, ... }, others = hostile creatures in
-- between, wet = you'll swim, side =, new = only seen on Forever }. What can be skinned: tools/skinnable.txt (CMaNGOS classic-db, GPL-3.0).
ns.SkinCamps = {
""" + "\n".join(skin_lines) + "\n}\n")
print("%d spots, %d skinning camps, %d bytes" % (len(lines), len(skin_lines), os.path.getsize(OUT)))
