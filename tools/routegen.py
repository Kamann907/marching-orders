#!/usr/bin/env python3
"""Wayfarer route generator.

Builds a leveling route by simulating a player: it picks up quests, travels to objective
areas, turns quests in, gains XP and levels up, always choosing the nearest useful action
and batching everything available at the same spot. Output is a Lua route file the addon loads.

Data comes from QuestieDB's Forever database (GPL-3.0), dumped to JSON by
tools/dump_questiedb.lua. Zone sizes come from the Classic WorldMapArea table.

Usage:
  python3 tools/routegen.py --data ../qdata --config tools/routes/alliance_kalimdor_19_30.json
"""
import argparse
import csv
import json
import math
import os
import sys
from collections import defaultdict

RACE_BITS = {"Human": 1, "Orc": 2, "Dwarf": 4, "NightElf": 8, "Undead": 16, "Tauren": 32,
             "Gnome": 64, "Troll": 128}
CLASS_BITS = {"Warrior": 1, "Paladin": 2, "Hunter": 4, "Rogue": 8, "Priest": 16, "Shaman": 64,
              "Mage": 128, "Warlock": 256, "Druid": 1024}

# Classic XP needed to go from level L to L+1.
XP_TO_LEVEL = {1: 400, 2: 900, 3: 1400, 4: 2100, 5: 2800, 6: 3600, 7: 4500, 8: 5400, 9: 6500,
               10: 7600, 11: 8800, 12: 10100, 13: 11400, 14: 12900, 15: 14400, 16: 16000,
               17: 17700, 18: 19400, 19: 21300, 20: 23200, 21: 25200, 22: 27300, 23: 29400,
               24: 31700, 25: 34000, 26: 36400, 27: 38900, 28: 41400, 29: 44300, 30: 47400,
               31: 50800, 32: 54500, 33: 58600, 34: 62800, 35: 67100, 36: 71600, 37: 76100,
               38: 80800, 39: 85700, 40: 90700}

HEARTH_COOLDOWN = 3600  # seconds
FLY_SPEED = 30.0        # yards per second on a flight path
TERRAIN_DETOUR = 1.6    # walking between zones winds around mountains and rivers
FLIGHT_SUBNAMES = ("Gryphon Master", "Hippogryph Master", "Wind Rider Master", "Bat Handler",
                   "Flight Master")
# Boats between continents: (from continent, to continent) -> dock zone/x/y, landing zone/x/y, text.
BOATS = {
    (1, 0): ((148, 32.4, 43.8), (11, 4.6, 57.0), "Take the boat from Auberdine to Menethil Harbor"),
    (0, 1): ((11, 4.6, 57.0), (148, 32.4, 43.8), "Take the boat from Menethil Harbor to Auberdine"),
}
RUN_SPEED = 7.0         # yards per second on foot
SAME_SPOT = 60          # yards: actions this close are done together
KILL_XP_SHARE = 1.0     # kill XP earned while questing, roughly equal to quest XP in Classic-style leveling
LOG_LIMIT = 20          # quest log size kept free of one slot for pickups
ELITE_RANKS = {1, 2, 3}


def g(row, i, default=None):
    v = row.get(str(i)) if row else None
    return default if v is None else v


def as_list(v):
    """QuestieDB tables come out of the JSON dump as {"1": a, "2": b}."""
    if v is None:
        return []
    if isinstance(v, dict):
        return [v[k] for k in sorted(v, key=lambda k: int(k))]
    if isinstance(v, list):
        return v
    return [v]


class World:
    def __init__(self, data_dir, worldmap_csv):
        load = lambda n: json.load(open(os.path.join(data_dir, n)))
        self.quests = load("quest.json")
        self.npcs = load("npc.json")
        self.objects = load("object.json")
        self.items = load("item.json")
        self.area2map = load("area2map.json")
        self.questxp = load("questxp.json")
        self.zones = {}
        with open(worldmap_csv) as f:
            for row in csv.DictReader(f):
                if row["AreaID"] != "0":
                    self.zones[row["AreaID"]] = {
                        "name": row["AreaName"], "continent": int(row["MapID"]),
                        "left": float(row["LocLeft"]), "right": float(row["LocRight"]),
                        "top": float(row["LocTop"]), "bottom": float(row["LocBottom"]),
                    }

    def world(self, zone, x, y):
        """Zone percent -> (continent, worldX, worldY) yards."""
        z = self.zones.get(str(zone))
        if not z:
            return None
        wy = z["left"] - (x / 100.0) * (z["left"] - z["right"])
        wx = z["top"] - (y / 100.0) * (z["top"] - z["bottom"])
        return (z["continent"], wx, wy)

    def spawns(self, kind, eid, zones):
        table = self.npcs if kind == "npc" else self.objects
        row = table.get(str(eid))
        field = 7 if kind == "npc" else 4
        out = []
        for zone, pts in (g(row, field) or {}).items():
            if int(zone) in zones:
                for p in as_list(pts):
                    if isinstance(p, dict) and "1" in p:
                        out.append((int(zone), float(p["1"]), float(p["2"])))
        return out

    def flight_masters(self, faction_letter):
        out = []
        for nid, n in self.npcs.items():
            if any(t in (g(n, 14) or "") for t in FLIGHT_SUBNAMES) and faction_letter in (g(n, 13) or ""):
                for zone, pts in (g(n, 7) or {}).items():
                    for p in as_list(pts):
                        if isinstance(p, dict) and "1" in p and str(zone) in self.zones:
                            out.append((Loc(self, int(zone), float(p["1"]), float(p["2"])), g(n, 1)))
        return out

    def quest_xp(self, qid, qlevel):
        rec = self.questxp.get(str(qid))
        if rec:
            return rec[1]
        # Unknown (new Forever quest): typical full XP for the quest level.
        return int(60 + qlevel * qlevel * 4.5)


class Loc:
    __slots__ = ("zone", "x", "y", "w")

    def __init__(self, world, zone, x, y):
        self.zone, self.x, self.y = zone, x, y
        self.w = world.world(zone, x, y)


ZONE_CHANGE_PENALTY = 2500  # finish a zone before leaving it
CONTINENT_PENALTY = 50000   # boat or portal: only when nothing nearby is left


def dist(a, b):
    if a.w is None or b.w is None:
        return 99999
    if a.w[0] != b.w[0]:
        return CONTINENT_PENALTY
    return math.hypot(a.w[1] - b.w[1], a.w[2] - b.w[2])


def cost(a, b):
    """Travel cost used for planning: distance plus a penalty for changing zones."""
    return dist(a, b) + (ZONE_CHANGE_PENALTY if a.zone != b.zone else 0)


def zone_name(world, zone):
    raw = world.zones[str(zone)]["name"]
    pretty = {"StonetalonMountains": "Stonetalon Mountains", "Barrens": "The Barrens",
              "Hilsbrad": "Hillsbrad Foothills", "Redridge": "Redridge Mountains",
              "Arathi": "Arathi Highlands", "Alterac": "Alterac Mountains",
              "Stranglethorn": "Stranglethorn Vale", "ThousandNeedles": "Thousand Needles",
              "Elwynn": "Elwynn Forest", "LochModan": "Loch Modan", "DunMorogh": "Dun Morogh"}
    if raw in pretty:
        return pretty[raw]
    return "".join(" " + c if c.isupper() and i else c for i, c in enumerate(raw))


def cluster_center(world, pts):
    """Center of the densest group of spawn points (yards-based grid)."""
    if not pts:
        return None
    if len(pts) == 1:
        return Loc(world, *pts[0])
    locs = [Loc(world, *p) for p in pts]
    best, best_n = None, -1
    for a in locs:
        near = [b for b in locs if dist(a, b) <= 120]
        if len(near) > best_n:
            best, best_n = near, len(near)
    zone = max(set(l.zone for l in best), key=lambda z: sum(1 for l in best if l.zone == z))
    same = [l for l in best if l.zone == zone]
    cx = sum(l.x for l in same) / len(same)
    cy = sum(l.y for l in same) / len(same)
    # Snap to the real spawn nearest the average so the point is never inside a wall.
    snap = min(same, key=lambda l: (l.x - cx) ** 2 + (l.y - cy) ** 2)
    return Loc(world, snap.zone, snap.x, snap.y)


class Quest:
    def __init__(self, qid, row, world, zones):
        self.id = qid
        self.name = g(row, 1)
        self.req_level = g(row, 4, 1)
        self.level = g(row, 5, self.req_level)
        self.pre_single = [int(q) for q in as_list(g(row, 13))]
        self.pre_group = [int(q) for q in as_list(g(row, 12))]
        self.exclusive = [int(q) for q in as_list(g(row, 16))]
        self.breadcrumb_for = g(row, 27)
        self.text = (as_list(g(row, 8)) or [None])[0]
        self.xp = world.quest_xp(qid, self.level)
        self.start = self.end = None
        self.start_name = self.end_name = None
        self.objectives = []  # list of {"loc", "text", "index"}
        self.elite = False
        self.ok = self._locate(row, world, zones)

    def _endpoint(self, field, world, zones):
        refs = field or {}
        for kind_key, kind in (("1", "npc"), ("2", "object")):
            for eid in as_list(refs.get(kind_key)):
                pts = world.spawns(kind, eid, zones)
                if pts:
                    row = (world.npcs if kind == "npc" else world.objects).get(str(eid))
                    if kind == "npc" and "A" not in (g(row, 13) or ""):
                        continue
                    return Loc(world, *pts[0]), g(row, 1)
        return None, None

    def _locate(self, row, world, zones):
        if as_list((g(row, 2) or {}).get("3")):
            return False  # item-started quests need the drop first; skipped in v1
        self.start, self.start_name = self._endpoint(g(row, 2), world, zones)
        self.end, self.end_name = self._endpoint(g(row, 3), world, zones)
        if not self.start or not self.end:
            return False
        obj = g(row, 10) or {}
        index = 0
        for c in as_list(obj.get("1")):  # creatures
            index += 1
            cid = as_list(c)[0]
            if g(world.npcs.get(str(cid)), 6, 0) in ELITE_RANKS:
                self.elite = True
            self._add_obj(world, world.spawns("npc", cid, zones), index, as_list(c))
        for o in as_list(obj.get("2")):  # objects
            index += 1
            self._add_obj(world, world.spawns("object", as_list(o)[0], zones), index, as_list(o))
        for it in as_list(obj.get("3")):  # items
            index += 1
            item = world.items.get(str(as_list(it)[0])) or {}
            pts = []
            for npc in as_list(g(item, 2)):
                if g(world.npcs.get(str(npc)), 6, 0) in ELITE_RANKS:
                    continue
                pts += world.spawns("npc", npc, zones)
            for ob in as_list(g(item, 3)):
                pts += world.spawns("object", ob, zones)
            self._add_obj(world, pts, index, as_list(it))
        for kc in as_list(obj.get("5")):  # kill credit
            index += 1
            pts = []
            for cid in as_list(as_list(kc)[0]):
                pts += world.spawns("npc", cid, zones)
            self._add_obj(world, pts, index, None)
        trig = g(row, 9)
        if trig:
            t = as_list(trig)
            for zone, coords in (t[1] if len(t) > 1 and isinstance(t[1], dict) else {}).items():
                if int(zone) in zones:
                    p = as_list(coords)[0]
                    index += 1
                    self.objectives.append({"loc": Loc(world, int(zone), float(p["1"]), float(p["2"])),
                                            "index": index, "text": t[0]})
                    break
        # Objectives with no spawn data in these zones make the quest unroutable.
        return all(o["loc"] is not None for o in self.objectives)

    def _add_obj(self, world, pts, index, raw):
        self.objectives.append({"loc": cluster_center(world, pts), "index": index, "text": None})


def build_route(world, cfg):
    zones = set(cfg["zones"])
    race_bit, class_bit = RACE_BITS[cfg["race"]], CLASS_BITS[cfg["class"]]
    level, xp = cfg["startLevel"], 0
    cap = cfg["endLevel"]

    pool = {}
    for qid_s, row in world.quests.items():
        qid = int(qid_s)
        if g(row, 17) not in zones and g(row, 17) not in cfg.get("extraSorts", []):
            continue
        races, classes = g(row, 6, 0), g(row, 7, 0)
        if races and not races & race_bit:
            continue
        if classes and not classes & class_bit:
            continue
        if g(row, 24, 0) & 1 or g(row, 18) or g(row, 30) or g(row, 31):
            continue  # repeatable, profession, spell or spec gated
        if g(row, 5, 0) < cfg["startLevel"] - 4 or g(row, 4, 1) > cap:
            continue
        q = Quest(qid, row, world, zones)
        if q.ok and not (q.elite and cfg.get("skipElite", True)):
            pool[qid] = q

    done, log, given_up = set(), {}, set()
    # Quests from earlier zones that unlock these are assumed done when below the start level.
    def prereqs_met(q):
        def met(p):
            if p in done:
                return True
            if p in pool:
                return False
            row = world.quests.get(str(p))
            return row is not None and g(row, 5, 99) < cfg["startLevel"]
        if q.pre_group and not all(met(p) for p in q.pre_group):
            return False
        if q.pre_single and not any(met(p) for p in q.pre_single):
            return False
        return True

    def available(q, here=False):
        if q.id in done or q.id in log or q.id in given_up:
            return False
        if any(e in done or e in log for e in q.exclusive):
            return False
        if q.breadcrumb_for and (q.breadcrumb_for not in pool or q.breadcrumb_for in done):
            return False
        # Quests are worth a trip when about our level; standing at the giver, take harder ones too.
        top = level + (6 if here else 3)
        return level >= q.req_level and q.level <= top and q.level >= level - 4 and prereqs_met(q)

    pos = pool[cfg["startQuest"]].start if cfg.get("startQuest") in pool else Loc(world, *cfg["start"])
    steps, current_zone = [], pos.zone

    def add(step, loc):
        nonlocal current_zone
        if loc.zone != current_zone and step["type"] not in ("fly", "travel", "hearth", "boat"):
            steps.append({"type": "travel", "text": "Travel to " + zone_name(world, loc.zone),
                          "mapID": world.area2map.get(str(loc.zone)), "x": loc.x / 100, "y": loc.y / 100})
        current_zone = loc.zone
        step.update({"mapID": world.area2map.get(str(loc.zone)), "x": round(loc.x / 100, 4),
                     "y": round(loc.y / 100, 4)})
        steps.append(step)

    def gain(amount):
        nonlocal level, xp
        xp += amount
        while level < 60 and xp >= XP_TO_LEVEL.get(level, 99999):
            xp -= XP_TO_LEVEL[level]
            level += 1
            steps.append({"type": "level", "level": level})

    phases = cfg.get("phases") or [{"zones": cfg["zones"], "until": cap}]
    phase_i = 0
    clock = {"t": 0.0, "hearth": -HEARTH_COOLDOWN}
    bind = {"loc": Loc(world, *cfg["bind"][:3]), "name": cfg["bind"][3]} if cfg.get("bind") else None
    bound_phase = {0} if bind else set()

    def travel_time(a, b):
        return dist(a, b) / RUN_SPEED

    def maybe_hearth(target):
        """Hearth first when it saves real time and the stone is ready."""
        if not bind or clock["t"] - clock["hearth"] < HEARTH_COOLDOWN:
            return
        direct = travel_time(pos, target)
        via = 10 + travel_time(bind["loc"], target)
        if direct - via >= 120 and dist(pos, bind["loc"]) > 300:
            steps.append({"type": "hearth", "text": "Hearth to " + bind["name"],
                          "mapID": world.area2map.get(str(bind["loc"].zone)),
                          "x": round(bind["loc"].x / 100, 4), "y": round(bind["loc"].y / 100, 4)})
            clock["hearth"] = clock["t"]
            clock["t"] += 10
            return bind["loc"]

    flight_masters = world.flight_masters(cfg["faction"][0])

    def walk_time(a, b):
        t = travel_time(a, b)
        return t * TERRAIN_DETOUR if a.zone != b.zone else t

    def plan_trip(target, start=None):
        """Fly or take a boat when it beats walking. Returns the new position, or None."""
        cur = start or pos
        if cur.w and target.w and cur.w[0] != target.w[0]:
            boat = BOATS.get((cur.w[0], target.w[0]))
            if not boat:
                return None
            dock, land, text = Loc(world, *boat[0]), Loc(world, *boat[1]), boat[2]
            fm = [f for f in flight_masters if f[0].w and f[0].w[0] == cur.w[0]]
            if fm and walk_time(cur, dock) > 120:
                src = min(fm, key=lambda f: dist(cur, f[0]))
                dst = min(fm, key=lambda f: dist(f[0], dock))
                if src is not dst:
                    add({"type": "goto", "text": "Go to %s, the flight master" % src[1]}, src[0])
                    add({"type": "fly", "npc": dst[1], "text": "Fly to " + zone_name(world, dst[0].zone)}, dst[0])
            add({"type": "boat", "text": text}, land)
            clock["t"] += 300
            return plan_trip(target, land) or land
        same = [f for f in flight_masters if f[0].w and cur.w and f[0].w[0] == cur.w[0]]
        if not same:
            return None
        src = min(same, key=lambda f: dist(cur, f[0]))
        dst = min(same, key=lambda f: dist(f[0], target))
        if src is dst:
            return None
        by_air = travel_time(cur, src[0]) + 20 + dist(src[0], dst[0]) / FLY_SPEED + walk_time(dst[0], target)
        if by_air + 60 >= walk_time(cur, target):
            return None
        if dist(cur, src[0]) > SAME_SPOT:
            add({"type": "goto", "text": "Go to %s, the flight master" % src[1]}, src[0])
        add({"type": "fly", "npc": dst[1], "text": "Fly to " + zone_name(world, dst[0].zone)}, dst[0])
        clock["t"] += by_air - walk_time(dst[0], target)
        return dst[0]

    def choose_inn(zones_):
        """Friendly innkeeper nearest the middle of this phase's quest givers."""
        starts = [q.start for q in pool.values() if q.start.zone in zones_ and q.id not in done]
        if not starts:
            return None
        inns = []
        for nid, n in world.npcs.items():
            if (g(n, 15, 0) & 128) and cfg["faction"][0] in (g(n, 13) or ""):
                for p in world.spawns("npc", int(nid), zones_):
                    inns.append((Loc(world, *p), g(n, 1)))
        if not inns:
            return None
        return min(inns, key=lambda inn: sum(dist(inn[0], s0) for s0 in starts))
    for _ in range(5000):
        if level >= cap or phase_i >= len(phases):
            break
        phase = phases[phase_i]
        pz = set(phase["zones"])
        if phase_i not in bound_phase:
            bound_phase.add(phase_i)
            inn = choose_inn(pz)
            if inn and (not bind or dist(inn[0], bind["loc"]) > 300):
                town = phase.get("town") or zone_name(world, inn[0].zone)
                moved = plan_trip(inn[0])
                if moved:
                    pos = moved
                add({"type": "bind", "npc": inn[1], "text": "Set your hearthstone with " + inn[1]}, inn[0])
                bind = {"loc": inn[0], "name": town}
                pos = inn[0]
        if level >= phase["until"]:
            phase_i += 1
            continue
        actions = []
        for q in log.values():
            left = [o for o in q.objectives if o["index"] not in q.done_obj]
            if not left and q.end.zone in pz:
                actions.append((cost(pos, q.end), 0, "turnin", q, None))
            for o in left:
                if o["loc"].zone in pz and q.level <= level + 3:
                    actions.append((cost(pos, o["loc"]), 2, "obj", q, o))
        if len(log) < LOG_LIMIT:
            for q in pool.values():
                if q.start.zone in pz and available(q, dist(pos, q.start) <= SAME_SPOT):
                    actions.append((cost(pos, q.start) * 1.15, 1, "accept", q, None))
        if not actions:
            # Nothing doable: if level-locked quests remain, grind to the next level.
            locked = [q.req_level for q in pool.values() if q.id not in done and q.id not in given_up
                      and q.start.zone in pz and q.req_level > level and prereqs_met(q)]
            locked += [q.level - 3 for q in log.values() if q.level > level + 3]
            if not locked or level >= cap:
                phase_i += 1
                continue
            target = min(locked)
            steps.append({"type": "grind", "level": target, "text": "Grind mobs here until level %d" % target,
                          "mapID": world.area2map.get(str(pos.zone)), "x": round(pos.x / 100, 4),
                          "y": round(pos.y / 100, 4)})
            gain(sum(XP_TO_LEVEL[l] for l in range(level, target)) - xp)
            continue
        actions.sort(key=lambda a: (a[0] > SAME_SPOT, a[0] if a[0] > SAME_SPOT else a[1], a[0]))
        d, _, kind, q, o = actions[0]
        target = q.start if kind == "accept" else q.end if kind == "turnin" else o["loc"]
        if d > SAME_SPOT:
            jumped = maybe_hearth(target)
            if jumped:
                pos = jumped
            moved = plan_trip(target)
            if moved:
                pos = moved
            clock["t"] += walk_time(pos, target)
        clock["t"] += 10 if kind != "obj" else 180
        if kind == "accept":
            q.done_obj = set()
            log[q.id] = q
            add({"type": "accept", "questID": q.id, "title": q.name, "npc": q.start_name}, q.start)
            pos = q.start
            if not q.objectives:
                pass
        elif kind == "obj":
            q.done_obj.add(o["index"])
            batch = [o]
            # Everything else whose objective area is right here gets done in the same visit.
            for other in log.values():
                for oo in other.objectives:
                    if oo["index"] not in other.done_obj and dist(o["loc"], oo["loc"]) <= SAME_SPOT * 2:
                        other.done_obj.add(oo["index"])
                        if other is not q:
                            batch.append(oo)
            remaining = [x for x in q.objectives if x["index"] not in q.done_obj]
            step = {"type": "complete" if not remaining else "objective", "questID": q.id,
                    "title": q.name}
            if remaining:
                step["objective"] = o["index"]
            add(step, o["loc"])
            pos = o["loc"]
            gain(int(q.xp * KILL_XP_SHARE / max(1, len(q.objectives))))
        else:
            add({"type": "turnin", "questID": q.id, "title": q.name, "npc": q.end_name}, q.end)
            pos = q.end
            del log[q.id]
            done.add(q.id)
            gain(q.xp)
    return steps, level, len(done)


def tidy(steps):
    """Merge level markers and collapse back-to-back travel notes."""
    out = []
    for s in steps:
        if s["type"] == "travel" and out and out[-1]["type"] == "travel":
            out[-1] = s
            continue
        out.append(s)
    # The addon checks level steps against the real character, so keep only milestones.
    return [s for s in out if s["type"] != "level"]


def lua_value(v):
    if isinstance(v, str):
        return '"' + v.replace("\\", "\\\\").replace('"', '\\"') + '"'
    if isinstance(v, float):
        return ("%.4f" % v).rstrip("0").rstrip(".")
    return str(v)


def write_lua(path, cfg, steps):
    keys = ["type", "questID", "objective", "title", "npc", "text", "level", "mapID", "x", "y"]
    with open(path, "w") as f:
        f.write("-- GENERATED by tools/routegen.py from QuestieDB Forever data (GPL-3.0). Do not edit.\n")
        f.write("local _, ns = ...\n\n")
        f.write("ns.RegisterRoute({\n")
        f.write('\tid = %s, name = %s, faction = %s, minLevel = %d, maxLevel = %d,\n' % (
            lua_value(cfg["id"]), lua_value(cfg["name"]), lua_value(cfg["faction"]),
            cfg["startLevel"], cfg["endLevel"]))
        f.write("\tsteps = {\n")
        for s in steps:
            parts = ["%s = %s" % (k, lua_value(s[k])) for k in keys if s.get(k) is not None]
            f.write("\t\t{ " + ", ".join(parts) + " },\n")
        f.write("\t},\n})\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", required=True)
    ap.add_argument("--worldmap", required=True)
    ap.add_argument("--config", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    cfg = json.load(open(args.config))
    world = World(args.data, args.worldmap)
    steps, level, count = build_route(world, cfg)
    steps = tidy(steps)
    write_lua(args.out, cfg, steps)
    print("%s: %d steps, %d quests, simulated level %d" % (cfg["id"], len(steps), count, level))


if __name__ == "__main__":
    sys.exit(main())
