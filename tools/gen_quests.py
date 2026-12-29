#!/usr/bin/env python3
"""Builds Data/Quests.lua and Data/QuestsHorde.lua, every quest players have been seen doing on Forever, from the
QuestieDB Forever database (GPL-3.0, github.com/Questie/QuestieDB). The database is read as plain data: a small
parser walks its Lua tables, nothing in it is ever run.

    python3 -I tools/gen_quests.py /path/to/QuestieDB Data/Quests.lua Alliance
    python3 -I tools/gen_quests.py /path/to/QuestieDB Data/QuestsHorde.lua Horde
"""
import math
import os
import re
import sys

ROOT, OUT = sys.argv[1], sys.argv[2]
SIDE = sys.argv[3] if len(sys.argv) > 3 else "Alliance"
OTHER = "A" if SIDE == "Horde" else "H"

TOKEN = re.compile(r'''
    (?P<ws>\s+|--\[\[.*?\]\]|--[^\n]*)
  | (?P<long>\[\[.*?\]\])
  | (?P<str>"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')
  | (?P<num>0x[0-9a-fA-F]+|\d+\.?\d*(?:[eE][-+]?\d+)?|\.\d+)
  | (?P<name>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<op>\.\.\.|\.\.|==|~=|<=|>=|[-+*/%^\#<>=(){}\[\];:,.])
''', re.X | re.S)


class Unknown:  # anything that isn't plain data (a function call, a name we don't know)
    pass


UNKNOWN = Unknown()


class Parser:
    def __init__(self, text, pos, env):
        self.text, self.pos, self.env = text, pos, env
        self.tok = None
        self.next()

    def next(self):
        while True:
            m = TOKEN.match(self.text, self.pos)
            if not m:
                self.tok = ("eof", None)
                return
            self.pos = m.end()
            if m.lastgroup != "ws":
                self.tok = (m.lastgroup, m.group())
                return

    def take(self, op):
        if self.tok[1] != op:
            raise SyntaxError("wanted %s got %r at %d: %r" % (op, self.tok, self.pos, self.text[self.pos - 60:self.pos + 30]))
        self.next()

    def expr(self):
        v = self.term()
        while self.tok[1] in ("+", "-", "*", "/", "..", "or", "and"):
            op = self.tok[1]
            self.next()
            w = self.term()
            if v is UNKNOWN or w is UNKNOWN:
                v = UNKNOWN if op != "or" else (w if v is UNKNOWN else v)
            elif op == "+":
                v = v + w
            elif op == "-":
                v = v - w
            elif op == "*":
                v = v * w
            elif op == "/":
                v = v / w
            elif op == "..":
                v = str(v) + str(w)
            elif op == "or":
                v = v if v is not None else w
            else:
                v = w
        return v

    def term(self):
        kind, t = self.tok
        if kind == "str":
            self.next()
            return re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t"}.get(m.group(1), m.group(1)), t[1:-1])
        if kind == "long":
            self.next()
            return t[2:-2]
        if kind == "num":
            self.next()
            return int(t, 16) if t.startswith("0x") else (float(t) if ("." in t or "e" in t or "E" in t) else int(t))
        if t == "{":
            return self.table()
        if t == "-":
            self.next()
            v = self.term()
            return -v if isinstance(v, (int, float)) else UNKNOWN
        if t == "(":
            self.next()
            v = self.expr()
            self.take(")")
            return v
        if kind == "name":
            self.next()
            if t == "nil":
                return None
            if t in ("true", "false"):
                return t == "true"
            if t == "function":
                self.skip_function()
                return UNKNOWN
            v = self.env.get(t, UNKNOWN)
            while True:
                if self.tok[1] == ".":
                    self.next()
                    key = self.tok[1]
                    self.next()
                    v = v.get(key, UNKNOWN) if isinstance(v, dict) else UNKNOWN
                elif self.tok[1] == ":":
                    self.next()
                    self.next()
                elif self.tok[1] == "[":
                    self.next()
                    k = self.expr()
                    self.take("]")
                    v = v.get(k, UNKNOWN) if isinstance(v, dict) and not isinstance(k, (dict, Unknown)) else UNKNOWN
                elif self.tok[1] == "(":
                    depth = 0
                    while True:
                        if self.tok[1] == "(":
                            depth += 1
                        elif self.tok[1] == ")":
                            depth -= 1
                        elif self.tok[0] == "eof":
                            raise SyntaxError("eof in call")
                        self.next()
                        if depth == 0:
                            break
                    v = UNKNOWN
                elif self.tok[0] == "str" or self.tok[1] == "{":
                    return v
                else:
                    return v
        raise SyntaxError("unexpected %r at %d: %r" % (self.tok, self.pos, self.text[self.pos - 80:self.pos + 40]))

    def skip_function(self):
        depth = 1
        while depth:
            t = self.tok[1]
            if t in ("function", "if", "do"):
                depth += 1
            elif t == "end":
                depth -= 1
            elif self.tok[0] == "eof":
                raise SyntaxError("eof in function")
            self.next()

    def table(self):
        self.take("{")
        out, n = {}, 1
        while self.tok[1] != "}":
            if self.tok[1] == "[":
                self.next()
                k = self.expr()
                self.take("]")
                self.take("=")
                v = self.expr()
                if not isinstance(k, (dict, Unknown)):
                    out[k] = v
            elif self.tok[0] == "name" and self.text[self.pos:self.pos + 6].lstrip()[:1] == "=" and self.text[self.pos:self.pos + 6].lstrip()[:2] != "==":
                k = self.tok[1]
                self.next()
                self.take("=")
                out[k] = self.expr()
            else:
                v = self.expr()
                if v is not None:
                    out[n] = v
                n += 1
            if self.tok[1] in (",", ";"):
                self.next()
        self.take("}")
        return out


def read(path):
    return open(os.path.join(ROOT, path), encoding="utf-8", errors="replace").read()


def table_after(text, marker, env, start=0):
    i = text.index(marker, start)
    j = text.index("{", i + len(marker) - (1 if marker.endswith("{") else 0))
    return Parser(text, j, env).table()


# --- names the correction files use -------------------------------------------------------------------
zones = table_after(read("src/corrections/enum/zones.lua"), "constants.zoneIDs =", {})
exp = read("src/corrections/enum/expansions.lua")
race_by_id = table_after(exp, "constants.raceMaskById =", {})
alliance = race_by_id[1] + race_by_id[3] + race_by_id[4] + race_by_id[7]
horde = race_by_id[2] + race_by_id[5] + race_by_id[6] + race_by_id[8]
fenv = {"raceMaskById": race_by_id, "classicAlliance": alliance, "classicHorde": horde, "foreverAlliance": alliance + race_by_id[95], "foreverHorde": horde + race_by_id[96]}
forever = table_after(exp, "Forever = {", fenv, exp.index("  -- Forever\n"))
races = forever["raceKeys"]
classes = forever.get("classKeys") or table_after(exp, "classKeys =", fenv)  # Forever keeps Classic's
ALLIANCE = races["ALL_ALLIANCE"] if isinstance(races.get("ALL_ALLIANCE"), int) else alliance + race_by_id[95]
HORDE = races["ALL_HORDE"] if isinstance(races.get("ALL_HORDE"), int) else sum(b for b in race_by_id.values() if not b & ALLIANCE)
SIDE_MASK = HORDE if SIDE == "Horde" else ALLIANCE
qenum = read("src/corrections/enum/quests.lua")
sort_keys = table_after(qenum, "sortKeys =", {}) if "sortKeys =" in qenum else {}


class Keys(dict):  # questKeys.name -> "name"
    def get(self, k, default=None):
        return k


skill_ids = table_after(read("src/corrections/enum/professions.lua"), "constants.professionKeys =", {})
faction_ids = table_after(read("src/corrections/enum/factions.lua"), "constants.factionIDs =", {})
ENV = {"profKeys": skill_ids, "factionIDs": faction_ids, "questKeys": Keys(), "npcKeys": Keys(), "objectKeys": Keys(), "itemKeys": Keys(), "zoneIDs": zones, "raceIDs": races, "classIDs": classes, "sortKeys": sort_keys,
       "npcRanks": {"NORMAL": 0, "ELITE": 1, "RARE_ELITE": 2, "RAREELITE": 2, "BOSS": 3, "WORLD_BOSS": 3, "RARE": 4}}


# --- base tables: positional rows -----------------------------------------------------------------------
def base(path, keys):
    text = read(path)
    names = {int(n): k for k, n in re.findall(r"^ {4}\['(\w+)'\] = (\d+)", text[:text.index("[[return")], re.M)}
    names = {n: k for n, k in names.items() if k in keys}
    rows = {}
    for m in re.finditer(r"^\[(\d+)\] = (\{.*\}),?\s*$", text, re.M):
        row = Parser(m.group(2), 0, {}).table()
        rows[int(m.group(1))] = {k: row[n] for n, k in names.items() if n in row}
    return rows


def correct(rows, path, keys, func="Load()"):
    text = read(path)
    i = text.find(":" + func)
    if i < 0:
        return 0
    m = re.compile(r"\n    return \{").search(text, i)
    if not m:
        return 0
    table = Parser(text, m.end() - 1, ENV).table()
    n = 0
    for rid, fields in table.items():
        if not isinstance(rid, int) or not isinstance(fields, dict):
            continue
        row = rows.setdefault(rid, {})
        for k, v in fields.items():
            if not isinstance(k, str) or v is UNKNOWN:
                continue
            add = k.endswith("_add")
            k = k[:-4] if add else k
            if k not in keys:
                continue
            if add and isinstance(row.get(k), dict) and isinstance(v, dict):
                row[k] = merge(row[k], v)
            elif v is None:
                row.pop(k, None)
            else:
                row[k] = v
            n += 1
    return n


def merge(a, b):
    out = dict(a)
    for k, v in b.items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            have = list(out[k].values())
            for w in v.values():
                if w not in have:
                    have.append(w)
            out[k] = {i + 1: w for i, w in enumerate(have)}
        elif k not in out:
            out[k] = v
        elif not isinstance(v, dict):
            out[max([i for i in out if isinstance(i, int)] or [0]) + 1] = v
    return out


QK = {"name", "startedBy", "finishedBy", "requiredLevel", "questLevel", "requiredRaces", "requiredClasses", "objectivesText", "triggerEnd", "objectives", "sourceItemId", "preQuestGroup",
      "preQuestSingle", "exclusiveTo", "zoneOrSort", "requiredSkill", "requiredMinRep", "requiredMaxRep", "nextQuestInChain", "questFlags", "specialFlags", "parentQuest", "breadcrumbForQuestId", "extraObjectives", "requiredSpell", "requiredSourceItems"}
NK = {"name", "minLevel", "maxLevel", "rank", "spawns", "friendlyToFaction"}
OK = {"name", "spawns"}
IK = {"name", "npcDrops", "objectDrops", "itemDrops", "vendors", "class", "questRewards"}
F = "src/corrections/Forever/"
print("reading base tables")
quests = base("data/Forever/foreverQuestDB.lua", QK)
npcs = base("data/Forever/foreverNpcDB.lua", NK)
objs = base("data/Forever/foreverObjectDB.lua", OK)
items = base("data/Forever/foreverItemDB.lua", IK)
print("base: %d quests, %d npcs, %d objects, %d items" % (len(quests), len(npcs), len(objs), len(items)))
# Forever's own texts often leave the number out ("Bring Stromgarde Badges to Captain Nials": seven of them), the old ones have it.

old_text = {i: " ".join(v for v in (r.get("objectivesText") or {}).values() if isinstance(v, str)) for i, r in quests.items() if isinstance(r.get("objectivesText"), dict)}
seen = set()
for rows, keys, files in ((quests, QK, ("legacy/classicQuestFixes.lua", "generated/foreverBaseQuest.lua", "traces/foreverQuestTraces.lua", "traces/foreverQuestRelationTraces.lua", "foreverQuestFixes.lua")),
                          (npcs, NK, ("legacy/classicNPCFixes.lua", "generated/foreverBaseNpc.lua", "traces/foreverNpcTraces.lua", "foreverNPCFixes.lua")),
                          (objs, OK, ("legacy/classicObjectFixes.lua", "generated/foreverBaseObject.lua", "traces/foreverObjectTraces.lua", "foreverObjectFixes.lua")),
                          (items, IK, ("legacy/classicItemFixes.lua", "generated/foreverBaseItem.lua", "traces/foreverItemTraces.lua", "foreverItemFixes.lua"))):
    for f in files:
        n = correct(rows, F + f, keys)
        print("  %-42s %6d fields" % (f, n))
text = read(F + "traces/foreverQuestTraces.lua")
seen = {int(x) for x in re.findall(r"^        \[(\d+)\] = \{", text, re.M)}
print("seen in play:", len(seen))

area2map = {}
for a, m in re.findall(r"\[(\d+)\]\s*=\s*(\d+),", read("support/Forever/Zones/areaIdToUiMapId.lua")):
    if int(m) > 0:
        area2map.setdefault(int(a), int(m))
xp = {}
for path in ("support/Forever/QuestXP/xpDB-classic.lua", "support/Forever/QuestXP/xpDB-traces.lua"):
    for q, lv, x in re.findall(r"\[(\d+)\] = \{(-?\d+), (\d+)\}", read(path)):
        xp[int(q)] = (int(lv), int(x))
drops = {}
dt = read("support/Forever/DropTables/classicItemDrops.lua")
for m in re.finditer(r"\[(\d+)\] = \{([^{}]*)\}", dt):
    drops[int(m.group(1))] = {int(n): float(p) for n, p in re.findall(r"\[(\d+)\] = ([\d.]+)", m.group(2))}
print("xp for %d quests, drop rates for %d items" % (len(xp), len(drops)))


def clean(t):
    return re.sub(r"[\^|~;\n\r\\\"]", " ", str(t)).strip()


# --- places ----------------------------------------------------------------------------------------------
CITIES = {1453, 1455, 1457, 1454, 1456, 1458, 2521}


def points(spawns):
    """{map: [(x, y)]} in 0-1 coordinates; instance spawns come back as map 0."""
    out = {}
    for zone, pts in (spawns or {}).items():
        if not isinstance(pts, dict):
            continue
        ui = area2map.get(zone) if isinstance(zone, int) else None
        for p in pts.values():
            if not isinstance(p, dict):
                continue
            x, y = p.get(1), p.get(2)
            if not isinstance(x, (int, float)) or not isinstance(y, (int, float)):
                continue
            if x < 0 or y < 0 or not ui:
                out.setdefault(0, []).append((0, 0))
            else:
                out.setdefault(ui, []).append((x / 100, y / 100))
    return out


# Dungeons by the zone their creatures stand in: number, name, and where you walk in (map, x, y). The nine new ones
# from guides published in December 2026 (gamingcy.com, almostgaming.com); in game the client's own list wins.
DOORS = [
    ("Ragefire Chasm", {2437}, (1454, .526, .490)), ("Hall of Thanes", {16919}, (1455, .435, .520)), ("Ruins of Lordaeron", {16611}, (1420, .620, .700)),
    ("Wailing Caverns", {718}, (1413, .460, .365)), ("The Deadmines", {1581, 10029}, (1436, .425, .717)), ("Shadowfang Keep", {209, 10014, 10015, 10016, 10017, 10018, 10019}, (1421, .448, .678)),
    ("Blackfathom Deeps", {719, 10020, 10021}, (1440, .145, .142)), ("The Stockade", {717}, (1453, .524, .700)), ("Excavation Site", {16732}, (1437, .478, .563)),
    ("City of Dalaran", {16544}, (1416, .080, .612)), ("Gnomeregan", {721, 133, 10030, 10031, 10032}, (1426, .243, .398)), ("Razorfen Kraul", {491, 1717}, (1413, .429, .902)),
    ("Scarlet Monastery", {796, 6109, 6386, 10008, 10009, 10010}, (1420, .826, .338)), ("The Drowned City", {16550}, (1434, .213, .278)), ("Razorfen Downs", {722}, (1413, .490, .939)),
    ("Krol'dok Stronghold", {16842}, (2548, .375, .373)), ("Uldaman", {1337, 1517, 10033}, (1418, .446, .121)), ("Zul'Farrak", {1176, 978}, (1446, .387, .201)),
    ("Maraudon", {2100, 10000}, (1443, .291, .625)), ("Alcaz Prison", {16620}, (1445, .753, .141)), ("Sunken Temple", {1477, 1417}, (1435, .699, .535)),
    ("Blackrock Depths", {1584, 1585}, (1427, .348, .853)), ("Blackmaw Hold", {16554}, (1447, .386, .332)), ("Blackrock Spire", {1583, 10003, 10004, 10005, 10006, 10007}, (1427, .348, .853)),
    ("Dire Maul", {2557, 10022, 10023, 10024, 10025, 10026, 10027}, (1444, .620, .310)), ("Stratholme", {2017, 10001}, (1423, .265, .104)), ("Scholomance", {2057, 10011, 10012, 10013}, (1422, .697, .732)),
    ("The Shaper's Terrace", {16667}, (1449, .481, .061)),
]
DOOR_OF = {z: i + 1 for i, (_, zones, _) in enumerate(DOORS) for z in zones}


def inside(spawns):
    """Which dungeons someone stands in."""
    return {DOOR_OF[z] for z, pts in (spawns or {}).items() if z in DOOR_OF and isinstance(pts, dict)}


def clusters(pts, reach=0.055, most=3):
    """The thickest groups of spawn points: [(x, y, n)], biggest first."""
    left, out = list(pts), []
    while left and len(out) < most:
        best = max(left, key=lambda p: sum(1 for q in left if abs(p[0] - q[0]) < reach and abs(p[1] - q[1]) < reach * 1.5))
        group = [q for q in left if abs(best[0] - q[0]) < reach and abs(best[1] - q[1]) < reach * 1.5]
        out.append((sum(q[0] for q in group) / len(group), sum(q[1] for q in group) / len(group), len(group)))
        left = [q for q in left if q not in group]
    top = out[0][2]
    return [c for c in out if c[2] >= max(1, top * 0.4)]


def spots(spawn_maps, prefer):
    """Up to three spots for an objective, in the quest's own zone when it's there."""
    maps = {m: p for m, p in spawn_maps.items() if m}
    if not maps:
        return []
    m = prefer if prefer in maps else max(maps, key=lambda k: len(maps[k]))
    return [(m, x, y, n) for x, y, n in clusters(maps[m])]


def place(kind, ids, prefer):
    """Where someone stands: (map, x, y, name) for the first one with a spot."""
    rows = {1: npcs, 2: objs}[kind]
    found = []
    for i in (ids or {}).values():
        row = rows.get(i)
        if not row:
            continue
        pts = {m: p for m, p in points(row.get("spawns")).items() if m}
        if pts:
            m = prefer if prefer in pts else max(pts, key=lambda k: len(pts[k]))
            x, y, _ = clusters(pts[m])[0]
            found.append((m, x, y, quoted(row.get("name") or "?") + ("#%d" % i if kind == 1 else "")))  # (somebody you can target, not a board or a crate)
    return found[0] if found else None


def ends(field, prefer):
    for kind in (1, 2):
        if isinstance(field, dict) and isinstance(field.get(kind), dict):
            p = place(kind, field[kind], prefer)
            if p:
                return p
    return None


# --- how much work an objective is -------------------------------------------------------------------------
ODD = {"teeth": "tooth", "feet": "foot", "geese": "goose", "mice": "mouse", "men": "man", "wolves": "wolf", "hooves": "hoof"}


def one_of(w):
    """axes -> axe, supplies -> supply, ears -> ear: "Bring 15 Bloodscalp Ears" is about the Bloodscalp Ear (Dec 22)."""
    w = re.sub(r"'s?$", "", w.lower())
    if w in ODD:
        return ODD[w]
    if w.endswith("ies") and len(w) > 4:
        return w[:-3] + "y"
    if w.endswith(("sses", "ches", "shes", "xes")) and w != "axes":
        return w[:-2]
    return w[:-1] if w.endswith("s") and not w.endswith("ss") and len(w) > 3 else w


def words(t):
    return [one_of(w)[:5] for w in re.findall(r"[A-Za-z']+", t or "")]


NUMBERS = {w: str(n) for n, w in enumerate("two three four five six seven eight nine ten eleven twelve".split(), 2)}
NUMBERS.update({"fifteen": "15", "twenty": "20", "thirty": "30", "forty": "40", "fifty": "50"})
old = ""  # the old game's text of the quest at hand


def count_for(name, text, default):
    """"Kill 10 Kobold Vermin" -> 10 for Kobold Vermin. Forever's text first, then the old one."""
    return count_in(name, text) or count_in(name, old) or default


def count_in(name, text):
    text = re.sub(r"\b(%s)\b" % "|".join(NUMBERS), lambda m: NUMBERS[m[0].lower()], text or "", flags=re.I)
    best, score = None, 0
    want = set(words(name)) - {"the", "of", "a"}
    need = len(want) if len(want) <= 2 else len(want) - 1  # "6 Kurzen Elite" must not count for Kurzen's Head
    for n, phrase in re.findall(r"(\d+)\s+((?:[A-Za-z][\w'\u2019-]*\s*){1,5})", text or ""):
        s = len(want & set(words(phrase)))
        if s >= need and s > score and 0 < int(n) <= 60:
            best, score = int(n), s
    return best


def lv(row):
    return row.get("maxLevel") or row.get("minLevel") or 0


standing = {}  # spot -> the creatures that can stand on it


def fights(ids, n):
    """How many fights n of these take. One spot can hold one of several creatures (panther or tigress, three kinds of troll): you walk
    past the others, and about half of them join in. (Dec 23: 10 Shadowmaw Panthers, on spots they share with tigresses, took far
    longer than 10 fights.)"""
    if not standing:
        for i, row in npcs.items():
            if row.get("friendlyToFaction") not in ("A", "H", "AH"):
                for m, p in points(row.get("spawns")).items():
                    for q in p if m else ():  # (inside a dungeon nobody has a spot)
                        standing.setdefault((m, q), set()).add(i)
    mine, shares = set(ids), []
    for i in mine:
        for m, p in points((npcs.get(i) or {}).get("spawns")).items():
            shares += [len(standing.get((m, q), mine) & mine) / max(1, len(standing.get((m, q), mine))) for q in p if m]
    share = sum(shares) / len(shares) if len(shares) >= 3 else 1
    return round(n * (1 + 0.5 * (1 / max(0.2, share) - 1))) if share < 0.85 else n


def seats(ids, rows, m):
    """How many places there are for these on map m: that many at a time, then you wait for them to come back. One creature (its level never
    varies) seen at many places is one that moves between them: "!"."""
    pts = {(round(x * 300), round(y * 300)) for i in ids for mm, p in points((rows.get(i) or {}).get("spawns")).items() if mm == m for x, y in p}
    return len(pts)


def alone(ids):
    """One of a kind: a single creature with a name of its own, whose level never varies."""
    if len(ids) != 1:
        return False
    r = npcs.get(ids[0]) or {}
    n = sum(len(p) for m, p in points(r.get("spawns")).items() if m)
    name = r.get("name") or ""
    odd = r.get("rank") in (1, 2, 3, 4) or len(name.split()) == 1 or re.search(r"['\u2019]|\bthe\b|\bof\b", name)
    return (r.get("minLevel") or 0) == (r.get("maxLevel") or 0) and n <= 20 and (n <= 3 or bool(odd))


alike = {}   # a creature's number -> everybody of its name a quest counts
things = {}  # the same for things on the ground


def who_to_look_for(ids, chosen, label=None, rate=None, usual=0):
    """The creatures for the target buttons: name#number, the most common where you'd go first, four at most. Just #number when it's
    the one the objective already names. rate: how often each drops the thing, usual: how often it drops around there; the ones that
    hardly ever do are left out."""
    rows = {}
    for i in ids:
        r = npcs.get(i) or {}
        often = (rate or {}).get(i, usual) if usual else 1
        if not r.get("name") or "[" in r["name"] or usual and often < usual * 0.3:  # ("[DNT] Kill Credit ...": nobody you'll meet)
            continue
        close = sum(1 for m, p in points(r.get("spawns")).items() for q in p if not chosen or any(m == c[0] and abs(q[0] - c[1]) < 0.09 and abs(q[1] - c[2]) < 0.13 for c in chosen))
        close *= min(often, usual * 2) if usual else 1
        n, most, i0 = rows.get(r["name"], (0, -1, i))
        rows[r["name"]] = (n + close, max(most, close), i if close > most else i0)
    out = sorted(rows.items(), key=lambda t: (-t[1][0], t[0]))
    out = ([e for e in out if e[1][0] > 0] or out)[:4]
    for n, (_, _, i) in out:
        alike.setdefault(i, set()).update(j for j in ids if (npcs.get(j) or {}).get("name") == n)
    return "/".join(("" if len(out) == 1 and n == label and '"' not in n else re.sub(r"[/#:]", " ", clean(quoted(n)))) + "#%d" % i for n, (_, _, i) in out)


def kill_part(ids, label, text, prefer, default=8):
    pts, elite, level = {}, False, 0
    for i in ids:
        row = npcs.get(i) or {}
        for m, p in points(row.get("spawns")).items():
            pts.setdefault(m, []).extend(p)
        elite = elite or row.get("rank") in (1, 2, 3)
        level = max(level, lv(row))
    name = label or (npcs.get(ids[0]) or {}).get("name") or "?"
    total = sum(len(p) for p in pts.values())
    one = alone(ids)
    n = count_for(name, text, 1 if total <= 3 or one else default)
    doors = set().union(*[inside((npcs.get(i) or {}).get("spawns")) for i in ids])
    chosen = spots(pts, prefer)
    return dict(kind="k", work=n, seats=seats(ids, npcs, chosen[0][0]) if chosen else 0, one=one, fights=fights(ids, n), name=name, mob=who_to_look_for(ids, chosen, name), spots=chosen, dungeon=bool(pts) and not any(pts), elite=elite, level=level, doors=doors)


def middle(rates):
    """The weighted median: half of the creatures around drop it more often, half less."""
    rates = sorted(rates)
    total, run = sum(n for _, n in rates), 0
    for r, n in rates:
        run += n
        if run * 2 >= total:
            return r
    return rates[-1][0]


def item_part(iid, label, text, prefer):
    row = items.get(iid) or {}
    name = label or row.get("name") or "?"
    n = count_for(name, text, 1) # (no number in front of it means one, or "some")
    rate = drops.get(iid) or {}
    from_npcs = [i for i in (row.get("npcDrops") or {}).values() if isinstance(i, int)]
    if from_npcs:
        pts, elite, level, seen_rates = {}, False, 0, {}
        for i in from_npcs:
            r = npcs.get(i) or {}
            for m, p in points(r.get("spawns")).items():
                pts.setdefault(m, []).extend(p)
                if i in rate:
                    seen_rates.setdefault(m, []).append((rate[i], len(p)))
        chosen = spots(pts, prefer)
        rows = [npcs.get(i) or {} for i in from_npcs]
        elite = len(rows) > 0 and all(r.get("rank") in (1, 2, 3) for r in rows)
        level = min([lv(r) for r in rows if lv(r)] or [0])
        # how often it really drops where you'd go for it: the middle one of the rates there, not the best on record (a mob
        known = (chosen and seen_rates.get(chosen[0][0])) or [x for l in seen_rates.values() for x in l]
        one = alone(from_npcs)
        chance = min(1.0, max(0.005, middle(known) / 100)) if known else 1.0 if one else 0.45 if len(from_npcs) < 6 else 0.35
        mob = who_to_look_for(from_npcs, chosen, None, rate, chance * 100) if chosen else None
        doors = set().union(*[inside((npcs.get(i) or {}).get("spawns")) for i in from_npcs])
        return dict(kind="i", seats=seats(from_npcs, npcs, chosen[0][0]) if chosen else 0, one=one, work=max(n, min(150, fights(from_npcs, round(n / chance)))), count=n, name=name, mob=mob, spots=chosen, dungeon=bool(pts) and not any(pts), elite=elite, level=level, doors=doors)
    from_objs = [i for i in (row.get("objectDrops") or {}).values() if isinstance(i, int)]
    if from_objs:
        pts = {}
        for i in from_objs:
            for m, p in points((objs.get(i) or {}).get("spawns")).items():
                pts.setdefault(m, []).extend(p)
        doors = set().union(*[inside((objs.get(i) or {}).get("spawns")) for i in from_objs])
        things.setdefault(from_objs[0], set()).update(from_objs)
        near = spots(pts, prefer)
        return dict(kind="o", work=n, seats=seats(from_objs, objs, near[0][0]) if near else 0, name=name, mob="@%d" % from_objs[0], spots=spots(pts, prefer), dungeon=bool(pts) and not any(pts), elite=False, level=0, doors=doors)
    vend = [i for i in (row.get("vendors") or {}).values() if isinstance(i, int) and i not in AWAY]
    p = place(1, {j: i for j, i in enumerate(vend)}, prefer) if vend else None
    paid = [i for i in (row.get("questRewards") or {}).values() if isinstance(i, int) and i in seen]
    if not p and paid:  # what another quest pays: "The Green Hills of Stranglethorn" wants the four chapters
        return dict(kind="q", work=paid[0], name=name, spots=[], dungeon=False, elite=False, level=0)
    seller = re.sub(r"[/:]", " ", clean(p[3])) if p else None
    return dict(kind="v" if p else "x", work=n, name=name, mob=seller, spots=[(p[0], p[1], p[2], 1)] if p else [], dungeon=False, elite=False, level=0)


def objective_parts(q, prefer):
    text = " ".join(v for v in (q.get("objectivesText") or {}).values() if isinstance(v, str))
    o = q.get("objectives") if isinstance(q.get("objectives"), dict) else {}
    parts = []
    for e in (o.get(1) or {}).values() if isinstance(o.get(1), dict) else ():
        if isinstance(e, dict) and isinstance(e.get(1), int):
            parts.append(kill_part([e[1]], e.get(2) if isinstance(e.get(2), str) else None, text, prefer))
    for e in (o.get(5) or {}).values() if isinstance(o.get(5), dict) else ():
        ids = [i for i in (e.get(1) or {}).values() if isinstance(i, int)] if isinstance(e, dict) and isinstance(e.get(1), dict) else []
        if ids:
            parts.append(kill_part(ids, e.get(3) if isinstance(e.get(3), str) else None, text, prefer))
    for e in (o.get(2) or {}).values() if isinstance(o.get(2), dict) else ():
        if isinstance(e, dict) and isinstance(e.get(1), int):
            row = objs.get(e[1]) or {}
            pts = points(row.get("spawns"))
            total = sum(len(p) for p in pts.values())
            name = e.get(2) if isinstance(e.get(2), str) else row.get("name") or "?"
            things.setdefault(e[1], set()).add(e[1])
            near = spots(pts, prefer)
            parts.append(dict(kind="o", seats=seats([e[1]], objs, near[0][0]) if near else 0, work=count_for(name, text, 1 if total <= 2 else 5), name=name, mob="@%d" % e[1], spots=spots(pts, prefer), dungeon=bool(pts) and not any(pts), elite=False, level=0, doors=inside(row.get("spawns"))))
    for e in (o.get(3) or {}).values() if isinstance(o.get(3), dict) else ():
        if isinstance(e, dict) and isinstance(e.get(1), int) and e[1] != q.get("sourceItemId"):
            part = item_part(e[1], None, text, prefer)
            # not a quest item (class 12): somebody may be selling it at the auction house
            if isinstance((items.get(e[1]) or {}).get("class"), int) and items[e[1]]["class"] != 12 and part["kind"] != "v":
                part["buy"] = "%d:%d" % (e[1], part.get("count") or part["work"])
            parts.append(part)
    t = q.get("triggerEnd")
    if isinstance(t, dict) and isinstance(t.get(2), dict):
        pts = points(t[2])
        parts.append(dict(kind="e", work=1, name=t.get(1) if isinstance(t.get(1), str) else "Go there", spots=spots(pts, prefer), dungeon=bool(pts) and not any(pts), elite=False, level=0))
    return parts, text


# --- the quests ------------------------------------------------------------------------------------------------
CLASS_BIT = {1: 1, 2: 2, 4: 3, 8: 4, 16: 5, 64: 7, 128: 8, 256: 9, 1024: 11}
SEASONAL = {v for k, v in sort_keys.items() if isinstance(v, int) and re.search(r"SEASON|FAIRE|FESTIVAL|MIDSUMMER|LUNAR|BREWFEST|LOVE|HALLOW|WINTER|NOBLE|CHILDREN|HARVEST|PVP|BATTLE|WAR_EFFORT|INVASION|EPIC|EVENT", k)}


# What the database leaves out. Read from the quests' own texts, and from what
# was recorded in play.
# Work without a row for it: without this they looked like "pick it up, hand it in, 5,650 XP".
HIDDEN = {88812: "Ravencrest Monument", 92169: "Blackthorne Pact wards", 93122: "Centaur points of interest", 93127: "Sentinel stones",
          93547: "Thorn seeds", 93572: "Draenei refugees", 93747: "Enchanted Seeds", 93828: "Dried Hanging Herbs", 95108: "Deadwood Death Mystics",
          95316: "Ashen Reign workstations", 96959: "Bonfires in Dae'gun", 97536: "Radioactive Refuse", 97540: "Lead Tooga to Torta",
          98918: "Win in Darkspear Islands"}
# Talks that want a reputation first.
NEEDS_REP = {1382, 1385, 94504, 96666}
# Only while the Darkmoon Faire is in town.
FAIRE = {7905, 7926}
# Objectives without a row whose places are known.
ADDED = {98221: [("o", "Attack Plan: Thelsamar", (1437, .493, .473)), ("o", "Attack Plan: Menethil Harbor", (1437, .459, .428)),
                 ("o", "Attack Plan: Ironforge", (1437, .385, .461)), ("o", "Attack Plan: Southshore", (1437, .454, .456))]}
PARTS = {9051: {0: dict(work=1, fights=0, elite=False)},  # stab a devilsaur with the barb, no kill
         5212: {0: dict(work=20, fights=0, spots=[], dungeon=True, mob=None, doors={next(i for i, d in enumerate(DOORS, 1) if d[0] == "Stratholme")})},
         96003: {}}
# Sold only while the Darkmoon Faire is in town: Lhara's thick leather.
AWAY = {14846}
MOVED = {1265: (None, (1445, .597, .412, "Archmage Tervosh")), 1266: ((1445, .597, .412, "Archmage Tervosh"), None),
         1324: (None, (1445, .451, .243, "Archmage Tervosh")), 1267: ((1445, .452, .242, "Lady Jaina Proudmoore"), (1445, .452, .242, "Lady Jaina Proudmoore"))}


def within(field):
    """The dungeons somebody in "startedBy" / "finishedBy" stands in."""
    out = set()
    for kind, rows in ((1, npcs), (2, objs)):
        for i in ((field.get(kind) or {}).values() if isinstance(field, dict) and isinstance(field.get(kind), dict) else ()):
            out |= inside((rows.get(i) or {}).get("spawns"))
    return out


def quoted(name):
    """Remy "Two Times": the marks are part of the name when you target him, and can't stand in a Lua string as they are."""
    return name.replace('"', "`")


LETTERS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+-"


def places(rows, ids):
    """Every spot they've been seen at: "map:xxyyxxyy...;map:...", each number in two letters, 4096 to a map's side. Two spots closer
    than 1/300 of the map are one."""
    maps = {}
    for i in ids:
        for m, p in points((rows.get(i) or {}).get("spawns")).items():
            if m:
                maps.setdefault(m, {}).update({(round(x * 300), round(y * 300)): (x, y) for x, y in p})
    two = lambda v: (lambda n: LETTERS[n // 64] + LETTERS[n % 64])(max(0, min(4095, round(v * 4096))))
    return ";".join("%d:%s" % (m, "".join(two(x) + two(y) for x, y in sorted(p.values()))) for m, p in sorted(maps.items()))


def pt(p):
    return "%d,%d,%d" % (p[0], round(p[1] * 1000), round(p[2] * 1000))


def ids(v):
    return ",".join(str(i) for i in v.values() if isinstance(i, int)) if isinstance(v, dict) else (str(v) if isinstance(v, int) and v else "")


goods = {}
errands = set()  # nothing to do but talk to somebody inside a dungeon
rows, stats = {}, dict(quests=0, full=0, noplace=0, horde=0, seasonal=0, repeat=0)
for qid, q in sorted(quests.items()):
    if qid not in seen or not q.get("name"):
        continue
    rr = q.get("requiredRaces") or 0
    if rr and not (rr & SIDE_MASK):
        stats["horde"] += 1
        continue
    if (q.get("specialFlags") or 0) & 1 or (q.get("questFlags") or 0) & 4096:
        stats["repeat"] += 1
        continue
    zone = q.get("zoneOrSort") or 0
    if zone in SEASONAL or qid in FAIRE:
        stats["seasonal"] += 1
        continue
    prefer = area2map.get(zone) if zone > 0 else None
    giver, taker = ends(q.get("startedBy"), prefer), ends(q.get("finishedBy"), prefer)
    from_item = False
    if not giver and isinstance(q.get("startedBy"), dict) and isinstance(q["startedBy"].get(3), dict):
        # it starts from something you find: when that lies on the ground somewhere, that's where to go (what creatures drop stays luck)
        for i in q["startedBy"][3].values():
            lies = [o for o in ((items.get(i) or {}).get("objectDrops") or {}).values() if isinstance(o, int)] if isinstance(i, int) else []
            if not giver and lies and len(lies) <= 4:
                giver = place(2, dict(enumerate(lies)), prefer)
                from_item = giver is not None
    if qid in MOVED:
        giver, taker = MOVED[qid][0] or giver, MOVED[qid][1] or taker
    ends_in = within(q.get("finishedBy")) if not taker else set()  # handed in inside a dungeon
    # someone only the Horde can talk to
    starts = [npcs.get(i) or {} for i in ((q.get("startedBy") or {}).get(1) or {}).values()] if isinstance(q.get("startedBy"), dict) and isinstance((q.get("startedBy") or {}).get(1), dict) else []
    if starts and not rr and all(n.get("friendlyToFaction") == OTHER for n in starts):
        stats["horde"] += 1
        continue
    old = old_text.get(qid, "")
    parts, text = objective_parts(q, prefer or (giver and giver[0]))
    for i, fix in PARTS.get(qid, {}).items():
        parts[i].update(fix)
    if not parts:
        parts = [dict(kind=k, work=1, name=n, spots=[at + (1,)], dungeon=False, elite=False, level=0) for k, n, at in ADDED.get(qid, ())]
    if not parts and qid in HIDDEN:
        parts = [dict(kind="x", work=1, name=HIDDEN[qid], spots=[], dungeon=False, elite=False, level=0)]
    level, x = xp.get(qid, (q.get("questLevel") or 0, 0))
    level = q.get("questLevel") if isinstance(q.get("questLevel"), int) and q.get("questLevel") > 0 else level
    if level <= 0:
        level = q.get("requiredLevel") or 1
    flags = ""
    if any(p["elite"] for p in parts):
        flags += "e"
    if any(p["dungeon"] for p in parts) or (zone > 0 and not prefer) or ends_in:
        flags += "d"
    if q.get("requiredSkill") or q.get("requiredSpell"):
        flags += "s"
    if q.get("requiredMinRep") or q.get("requiredMaxRep") or qid in NEEDS_REP:
        flags += "p"
    if not giver:
        flags += "n"
    if from_item:
        flags += "i"
    only = [i for i, b in race_by_id.items() if rr & b and b & SIDE_MASK] if rr and (rr & SIDE_MASK) != SIDE_MASK else []
    rc = q.get("requiredClasses") or 0
    cls = [i for b, i in CLASS_BIT.items() if rc & b] if rc and rc != 1503 else []
    # exactly what it asks for: "s185>225" cooking 225, "r72>3000" Friendly with Stormwind, "r72<9000" not yet Honored
    needs = []
    sk = q.get("requiredSkill")
    if isinstance(sk, dict) and isinstance(sk.get(1), int):
        needs.append("s%d>%d" % (sk[1], sk.get(2) if isinstance(sk.get(2), int) else 1))
    for key, sign in (("requiredMinRep", ">"), ("requiredMaxRep", "<")):
        r = q.get(key)
        if isinstance(r, dict) and isinstance(r.get(1), int) and isinstance(r.get(2), (int, float)):
            needs.append("r%d%s%d" % (r[1], sign, r[2]))
    if q.get("requiredSpell") or q.get("requiredSkill") and not needs or (q.get("requiredMinRep") or q.get("requiredMaxRep")) and not any(n[0] == "r" for n in needs) or qid in NEEDS_REP and not any(n[0] == "r" for n in needs):
        needs.append("?")  # something we can't read
    objective = ";".join("%s:%s:%s:%s%s" % (p["kind"], ("%d~%d" % (p["work"], p["fights"]) if p.get("fights", 0) > p["work"] else str(p["work"])) + ("*%d%s" % (p["seats"], "!" if p.get("one") else "") if p.get("seats") else ""), clean(p["name"]).replace(":", ""), "/".join("%d,%d,%d" % (s[0], round(s[1] * 1000), round(s[2] * 1000)) for s in p["spots"]),
                                            (":" + clean(p["mob"]).replace(":", "")) if p.get("mob") else "") for p in parts)
    row = [clean(q["name"]), level, q.get("requiredLevel") or 1, x, flags, ",".join(map(str, only)), ",".join(map(str, cls)),
           (pt(giver) + "," + clean(giver[3])) if giver else "", (pt(taker) + "," + clean(taker[3])) if taker else "", objective,
           ids(q.get("preQuestSingle")), ids(q.get("preQuestGroup")), ids(q.get("exclusiveTo")), ids(q.get("nextQuestInChain")), ids(q.get("parentQuest")), ids(q.get("breadcrumbForQuestId"))]
    # the dungeon it's done in: the one most of its parts share (or the only one it needs)
    votes = {d: 1 for d in ends_in}
    for p in parts:
        if p["dungeon"]:
            for d in p.get("doors") or ():
                votes[d] = votes.get(d, 0) + 1
    own = DOOR_OF.get(zone)
    door = own if own and (own in votes or not votes) and "d" in flags else max(votes, key=lambda d: (votes[d], -d)) if votes else None
    if "d" in flags and ("n" not in flags or ends_in) and len(votes) <= 3 and door:
        row.append(door)
    else:
        row.append("")
    row.append(",".join(needs))
    if row[16]:
        stats["doors"] = stats.get("doors", 0) + 1
    line = "^".join(str(v) for v in row).rstrip("^")
    rows[qid] = line
    if ends_in and not parts:
        errands.add(qid)
    buy = ["%s:%d" % (p["buy"], i + 1) for i, p in enumerate(parts) if p.get("buy")]
    if buy:
        goods[qid] = ",".join(buy)
    stats["quests"] += 1
    if giver and taker and all(p["spots"] or p["dungeon"] for p in parts):
        stats["full"] += 1
    if not giver and not taker:
        stats["noplace"] += 1
# The nine new dungeons' quests have no XP on record yet: guess from what other dungeon quests of that level pay
# (marked g, shown as "about").
known = {}
for qid, line in rows.items():
    f = line.split("^")
    if "d" in f[4] and int(f[3] or 0) > 0 and qid not in errands:  # (finding somebody in there pays like an errand)
        known.setdefault(int(f[1]), []).append(int(f[3]))
for qid, line in rows.items():
    f = line.split("^")
    if "d" in f[4] and "n" not in f[4] and int(f[3] or 0) == 0 and len(f) > 9 and f[9] and qid > 79000 and int(f[1]) >= 10:
        near = sorted(x for l, xs in known.items() if abs(l - int(f[1])) <= 2 for x in xs)
        if near:
            f[3], f[4] = str(int(round(near[len(near) // 2] * 0.9, -1))), f[4] + "g"
            rows[qid] = "^".join(f)
            stats["guessed"] = stats.get("guessed", 0) + 1
# Quest items by number: which quests want them and which hand them out, for cleaning out bags. Only what is a quest item and
# nothing else; what a quest pays, what a repeatable or seasonal quest takes, and what a quest nobody has been seen on wants stays out.
tied, hands_off = {}, set()
for qid, q in quests.items():
    if not q.get("name"):
        continue
    rr = q.get("requiredRaces") or 0
    if rr and not (rr & SIDE_MASK):
        continue
    o = q.get("objectives") if isinstance(q.get("objectives"), dict) else {}
    wants = {e[1] for e in (o.get(3) or {}).values() if isinstance(e, dict) and isinstance(e.get(1), int)} if isinstance(o.get(3), dict) else set()
    more = q.get("requiredSourceItems")
    wants |= {i for i in more.values() if isinstance(i, int)} if isinstance(more, dict) else set()
    gives = {q["sourceItemId"]} if isinstance(q.get("sourceItemId"), int) and q["sourceItemId"] else set()
    for i in wants | gives:
        row = items.get(i) or {}
        if row.get("class") != 12 or row.get("questRewards") or qid not in rows:
            hands_off.add(i)
        else:
            both = tied.setdefault(i, (set(), set()))
            both[0 if i in wants else 1].add(qid)
tied = {i: b for i, b in tied.items() if i not in hands_off}
stats["quest items"] = len(tied)
print(stats)
out = ["-- GENERATED by tools/gen_quests.py from the QuestieDB Forever database (github.com/Questie/QuestieDB, GPL-3.0).",
       "-- Do not edit by hand. %s quests that players have been seen doing on Forever, one line each:" % SIDE,
       "-- name ^ level ^ level needed ^ XP ^ flags (e elite, d dungeon, s needs a skill, p needs reputation, n no quest giver, i starts from an item lying at the giver's spot, g XP is a guess; tools/fix_xp.py: x the XP is the real one, b a dungeon quest without the flag) ^ races ^ classes",
       "-- ^ giver map,x,y,name#creature number ^ hand in map,x,y,name#creature number ^ objectives kind:kills or things:name:spots:mob (10~15: 10 of them take 15 fights, others share their spots; mob: name#creature number/..., the name left out when it's the objective's, or @object number); (q: what quest number so-and-so pays) ^ one of these first ^ all of these first",
       "-- ^ not with ^ next in the chain ^ only while on ^ leads to ^ dungeon number (ns.Doors) ^ what it asks for (s185>225: cooking 225, r72>3000: reputation, ?: something else). Coordinates are thousandths of the map.",
       "-- (*23 after a number of kills or things: that many places for them on that map; *17!: one creature that may be at any of them)",
       "local _, ns = ...",
       'if UnitFactionGroup and UnitFactionGroup("player") %s "Horde" then return end' % ("~=" if SIDE == "Horde" else "=="), "",
       "-- { name, map, x, y } of each dungeon's entrance, by its number in the lines below",
       "ns.Doors = {"] + ['\t{ "%s", %d, %.3f, %.3f },' % (n, *at) for n, _, at in DOORS] + ["}", "", "ns.QuestLines = {"]
out += ['[%d]="%s",' % (i, rows[i].replace("\\", "")) for i in sorted(rows)]
out += ["}", "", "-- What a quest asks for that isn't a quest item, so the auction house may have it: item:how many:which part, ...", "ns.QuestGoods = {"]
out += ['[%d]="%s",' % (i, goods[i]) for i in sorted(goods)]
out.append("}")
out += ["", "-- Quest items: |item:quests that want it/quests that hand it out|", "ns.QuestItems = \"|%s|\"" % "|".join(
    "%d:%s/%s" % (i, ",".join(map(str, sorted(w))), ",".join(map(str, sorted(g)))) for i, (w, g) in sorted(tied.items()))]
used = {k: set() for k in "#@"}
for line in rows.values():
    f = line.split("^")
    for part in f[9].split(";") if len(f) > 9 else ():
        b = part.split(":")
        if len(b) > 4 and b[0] in ("k", "i", "o"):
            for k, i in re.findall(r"([#@])(\d+)", b[4]):
                used[k].add(int(i))
for name, note, rows_, k, same in (("Spawns", "Every place the creatures a quest wants have been seen at, by creature number", npcs, "#", alike), ("Things", "The same for things on the ground, by object number", objs, "@", things)):
    out += ["", "-- %s: map:xxyyxxyy...;map:... (two letters a number, 4096 to a map's side)." % note, "ns.%s = {" % name]
    out += ['[%d]="%s",' % (i, t) for i in sorted(used[k]) for t in [places(rows_, same.get(i, {i}))] if t]
    out.append("}")
data = "\n".join(out) + "\n"
open(OUT, "w", encoding="utf-8").write(data)
print("%s: %d quests, %d KB" % (OUT, len(rows), len(data) // 1024))
