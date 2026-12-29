#!/usr/bin/env python3
"""Builds Data/Town.lua, what the quest planner stops for in town: vendors who repair, auction houses, banks, and who sells
weapons, arrows and bullets, quivers and bags. From the QuestieDB Forever database (GPL-3.0, github.com/Questie/QuestieDB),
read as plain data with the parser in gen_quests.py. Only people players have met on Forever (its play traces) are in.

    python3 -I tools/gen_town.py /path/to/QuestieDB Data/Town.lua
"""
import os
import re
import sys

ROOT, OUT = sys.argv[1], sys.argv[2]
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "gen_quests.py"), encoding="utf-8").read()
exec(compile(src[:src.index("QK = {")], "gen_quests.py", "exec"))  # the parser and the names, nothing else

F = "src/corrections/Forever/"
NK = {"name", "spawns", "friendlyToFaction", "subName", "npcFlags"}
IK = {"name", "vendors", "class", "subClass", "requiredLevel", "itemLevel", "npcDrops", "objectDrops", "itemDrops"}
npcs, items = base("data/Forever/foreverNpcDB.lua", NK), base("data/Forever/foreverItemDB.lua", IK)
for rows, keys, files in ((npcs, NK, ("legacy/classicNPCFixes.lua", "generated/foreverBaseNpc.lua", "traces/foreverNpcTraces.lua", "foreverNPCFixes.lua")),
                          (items, IK, ("legacy/classicItemFixes.lua", "generated/foreverBaseItem.lua", "traces/foreverItemTraces.lua", "foreverItemFixes.lua"))):
    for f in files:
        correct(rows, F + f, keys)
met = {int(x) for x in re.findall(r"^\s*\[(\d+)\] = \{", read(F + "traces/foreverNpcTraces.lua"), re.M)}
area2map = {}
for a, m in re.findall(r"\[(\d+)\]\s*=\s*(\d+),", read("support/Forever/Zones/areaIdToUiMapId.lua")):
    if int(m) > 0:
        area2map.setdefault(int(a), int(m))

BANKER, AUCTIONEER, REPAIR = 256, 4096, 16384
# what you pay these in isn't coin, or not everybody may buy
SPECIAL = re.compile(r"quartermaster|supply officer|pvp|battle|honor|zandalar|argent|timbermaw|artisan|lost and found|undermine|supplies and repair", re.I)


def flags(n):
    f = n.get("npcFlags")
    return f if isinstance(f, int) else 0


def where(nid):
    """(map, x, y) of someone players have met and can talk to, or None."""
    n = npcs.get(nid) or {}
    if nid not in met or n.get("friendlyToFaction") not in ("A", "H", "AH"):
        return None
    for zone, pts in (n.get("spawns") or {}).items():
        ui = area2map.get(zone) if isinstance(zone, int) else None
        if ui and isinstance(pts, dict):
            for p in pts.values():
                if isinstance(p, dict) and isinstance(p.get(1), (int, float)) and isinstance(p.get(2), (int, float)) and p[1] > 0 and p[2] > 0:
                    return ui, p[1] / 100, p[2] / 100
    return None


def text(s):
    return '"%s"' % re.sub(r'["\\]', "", str(s))


# who teaches each race to ride (the Skyborne's own stands on their starting isle: left out until somebody has seen where they learn it at 40)
RIDING = {"Horse Riding Instructor": "Human", "Ram Riding Instructor": "Dwarf", "Nightsaber Riding Instructor": "NightElf", "Mechanostrider Pilot": "Gnome",
          "Wolf Riding Instructor": "Orc", "Raptor Riding Trainer": "Troll", "Kodo Riding Instructor": "Tauren", "Undead Horse Riding Instructor": "Scourge"}
riding = {}
repair, auctions, banks = [], {}, {}
for nid, n in sorted(npcs.items()):
    at = where(nid)
    if not at:
        continue
    if n.get("subName") in RIDING:
        riding[RIDING[n["subName"]]] = (*at, n["name"])
    if flags(n) & REPAIR and not SPECIAL.search(n.get("subName") or ""):
        repair.append((*at, n["name"], n["friendlyToFaction"]))
    if flags(n) & AUCTIONEER and (n["name"] or "").startswith("Auctioneer"):
        auctions.setdefault((at[0], n["friendlyToFaction"]), []).append((*at, n["name"], n["friendlyToFaction"]))
    if flags(n) & BANKER and "Guild" not in (n.get("subName") or ""):
        banks.setdefault((at[0], n["friendlyToFaction"]), []).append((*at, n["name"], n["friendlyToFaction"]))

# weapons: the skill line each kind trains, by item subclass
SKILL = {0: 44, 1: 172, 2: 45, 3: 46, 4: 54, 5: 160, 6: 229, 7: 43, 8: 55, 10: 136, 13: 162, 15: 173, 18: 226, 19: 228}
AMMO = {2: "a", 3: "b"}
# what a quiver or pouch adds to your attack speed isn't in the data: only the good vendor ones, by level
QUIVERS, BAGS = {11362: 10, 7371: 30}, {4496: 6, 4498: 8, 4497: 10, 4499: 12}
sells = {}  # vendor -> weapons
for iid, x in items.items():
    if x.get("class") == 2 and x.get("subClass") in SKILL and iid < 190000 or iid >= 250000:
        for v in (x.get("vendors") or {}).values():
            sells.setdefault(v, set()).add(iid)
vendors, number = [], {}


def vendor(nid):
    if nid not in number:
        at = where(nid)
        if not at or SPECIAL.search(npcs[nid].get("subName") or ""):
            number[nid] = None
        else:
            vendors.append((*at, npcs[nid]["name"], npcs[nid]["friendlyToFaction"]))
            number[nid] = len(vendors)
    return number[nid]


def shops(x, least=0):
    out = [vendor(v) for v in sorted((x.get("vendors") or {}).values()) if isinstance(v, int) and (not least or len(sells.get(v, ())) >= least)]
    return sorted({n for n in out if n})


weapons, ammo, quivers, bags = [], [], [], []
for iid, x in sorted(items.items()):
    if 190000 <= iid < 250000 or not x.get("vendors"):
        continue
    c, sub, level = x.get("class"), x.get("subClass"), x.get("requiredLevel") or 0
    if c == 2 and sub in SKILL and level >= 3:
        s = shops(x, 3)
        if s:
            weapons.append((SKILL[sub], level, iid, s))
    elif c == 6 and sub in AMMO and level <= 40:
        s = shops(x)
        if s:
            ammo.append((AMMO[sub], level or 1, iid, s))
    elif iid in QUIVERS:
        quivers.append((iid, QUIVERS[iid], shops(x)))
    elif iid in BAGS:
        bags.append((iid, BAGS[iid], shops(x)))
weapons.sort()
ammo.sort()

out = ["-- GENERATED by tools/gen_town.py from the QuestieDB Forever database (github.com/Questie/QuestieDB, GPL-3.0). Do not edit by hand.",
       "-- Only people players have met on Forever. Faction: 'A', 'H' or 'AH'.",
       "local _, ns = ...", "", "-- Vendors who repair (they buy your junk too): { uiMapID, x, y, name, faction }", "ns.Repairers = {"]
out += ["\t{ %d, %.3f, %.3f, %s, \"%s\" }," % (m, x, y, text(n), f) for m, x, y, n, f in sorted(repair)]
for title, name, places in (("One auctioneer per auction house", "ns.Auctions", auctions), ("One banker per bank", "ns.Banks", banks)):
    out += ["}", "", "-- " + title, name + " = {"]
    for k in sorted(places):
        rows = places[k]
        mx, my = sum(r[1] for r in rows) / len(rows), sum(r[2] for r in rows) / len(rows)
        m, x, y, n, f = min(rows, key=lambda r: abs(r[1] - mx) + abs(r[2] - my))
        out.append("\t{ %d, %.3f, %.3f, %s, \"%s\" }," % (m, x, y, text(n), f))
assert len(riding) == len(RIDING), riding
out += ["}", "", "-- Who teaches your race to ride: { uiMapID, x, y, name }", "ns.RidingTrainers = {"]
out += ["\t%s = { %d, %.3f, %.3f, %s }," % (r, m, x, y, text(n)) for r, (m, x, y, n) in sorted(riding.items())]
# thread, dye and salt (t) or spices (c): what crafting and cooking need and no auction house should sell you
STAPLES = {"t": (4291, 2321), "c": (2692, 3713)}
staple = {}
for kind, ids in STAPLES.items():
    have = [set((items.get(i) or {}).get("vendors", {}).values()) for i in ids]
    for v in set.intersection(*have):
        at = where(v)
        if at and not SPECIAL.search(npcs[v].get("subName") or ""):
            staple.setdefault((*at, npcs[v]["name"], npcs[v]["friendlyToFaction"]), set()).add(kind)
out += ["}", "", "-- Who sells thread, dye and salt (t) and spices (c): { uiMapID, x, y, name, faction, kinds }", "ns.Supplies = {"]
out += ["\t{ %d, %.3f, %.3f, %s, \"%s\", \"%s\" }," % (m, x, y, text(n), f, "".join(sorted(k))) for (m, x, y, n, f), k in sorted(staple.items())]
out += ["}", "", "-- Who sells the things below: { uiMapID, x, y, name, faction }", "ns.Shops = {"]
out += ["\t{ %d, %.3f, %.3f, %s, \"%s\" }," % (m, x, y, text(n), f) for m, x, y, n, f in vendors]
out += ["}", "", "-- Weapons: { item, weapon skill line, level, shops }", "ns.ShopWeapons = {"]
out += ['\t{ %d, %d, %d, "%s" },' % (i, s, l, ",".join(map(str, v))) for s, l, i, v in weapons]
out += ["}", "", "-- Arrows (a) and bullets (b): { item, kind, level, shops }", "ns.ShopAmmo = {"]
out += ['\t{ %d, "%s", %d, "%s" },' % (i, k, l, ",".join(map(str, v))) for k, l, i, v in ammo]
out += ["}", "", "-- Quivers: { item, level, shops }, and bags: { item, slots, shops }", "ns.ShopQuivers = {"]
out += ['\t{ %d, %d, "%s" },' % (i, l, ",".join(map(str, v))) for i, l, v in sorted(quivers, key=lambda r: r[1])]
out += ["}", "ns.ShopBags = {"]
out += ['\t{ %d, %d, "%s" },' % (i, n, ",".join(map(str, v))) for i, n, v in sorted(bags, key=lambda r: r[1])]
out.append("}")
data = "\n".join(out) + "\n"
open(OUT, "w", encoding="utf-8").write(data)
print("%s: %d repairers, %d auction houses, %d banks, %d shops, %d weapons, %d kinds of ammo, %d quivers, %d bags, %d KB"
      % (OUT, len(repair), len(auctions), len(banks), len(vendors), len(weapons), len(ammo), len(quivers), len(bags), len(data) // 1024))
