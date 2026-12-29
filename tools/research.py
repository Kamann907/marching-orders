#!/usr/bin/env python3
"""Builds the research (research/findings/*.tsv) into the addon and keeps count of every row.

    python3 -I tools/research.py          (from the repo; -I needs the sys.path line below)

Writes Data/QuestNotes.lua, Data/Perils.lua, Data/Places.lua, Data/ZoneNotes.lua, Data/DungeonFacts.lua, Data/ProfTrainersMore.lua, Data/ClassFacts.lua,
corrects Data/Quests.lua and Data/QuestsHorde.lua in place (run it after tools/gen_quests.py and tools/fix_xp.py; running it twice changes nothing),
and research/ledger.tsv with one line for every row: file, line, state, where or why. States: used, right (the addon had it: checked here), out.
research/BUILT-IN.md is the count. A row nobody decided on stops the build.
"""
import collections
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from research_lib import HERE, Q, files, quests, rows  # noqa: E402
import research_step5  # noqa: E402
from research_notes import NAMES, ZONES, note, sentence, short, tidy  # noqa: E402

LEDGER = {}


def mark(r, state, why):
    key = (r["file"], r["line"])
    if key in LEDGER and LEDGER[key][0] == "used":
        return
    LEDGER[key] = (state, why)


def lua(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def num(s):
    return ("%.4f" % float(s)).rstrip("0").rstrip(".")


A, H = quests("Quests.lua"), quests("QuestsHorde.lua")
TEXT = {f: open(os.path.join(HERE, "Data", f), encoding="utf-8").read() for f in ("Quests.lua", "QuestsHorde.lua")}
DOORS = [d[0] for d in re.findall(r'\{ "([^"]+)", (\d+), ([\d.]+), ([\d.]+) \}', TEXT["Quests.lua"][:4000])]


def sides(i):
    i = int(i) if str(i).isdigit() else 0
    return [(t, t[i]) for t in (A, H) if i in t]


def door_of(text):
    """The dungeon a text names, by its number in ns.Doors."""
    found = {n + 1 for n, d in enumerate(DOORS) if d in text or (d == "The Stockade" and "Stockade" in text) or (d == "The Deadmines" and "Deadmines" in text) or (d == "The Shaper's Terrace" and "Shaper's Terrace" in text)}
    return found.pop() if len(found) == 1 else None


def norm(s):
    return re.sub(r"[^a-z0-9]", "", s.lower())


FLAGS, NAME, PARTS, DOOR = 4, 0, 9, 16
changed = collections.Counter()


def parts(v):
    return v[PARTS].split(";") if v[PARTS] else []


def put(v, i, new, what):
    ps = parts(v)
    if ps[i] != new:
        ps[i] = new
        v[PARTS] = ";".join(ps)
        changed[what] += 1


# ------------------------------------------------------------------------------------------------------------------
# 1. The quest lines: counts, one of a kind, places, dungeons
# ------------------------------------------------------------------------------------------------------------------
def set_count(qid, what, n, one=False, kind=None):
    """`what` in quest qid takes n. True when it's there (already or now)."""
    ok = False
    for _, v in sides(qid):
        for i, p in enumerate(parts(v)):
            b = p.split(":")
            if norm(b[2]) != norm(what):
                continue
            ok = True
            m = re.match(r"^(\d+)(?:~\d+)?((?:\*\d+)?)(!?)$", b[1])
            if not m:
                continue
            b[0] = kind or b[0]
            b[1] = "%d%s%s" % (n, m[2], "!" if one or m[3] else "")
            put(v, i, ":".join(b), "count")
    return ok


for r in rows("1-wrong-counts-all-levels"):
    m = re.match(r"(\d+) x (.*?) \(our data", r["value"])
    want, what = int(m[1]), m[2]
    before = changed["count"]
    for _, v in sides(r["id"]):
        for i, p in enumerate(parts(v)):
            b = p.split(":")
            if norm(b[2]) == norm(what):
                if b[0] == "q":  # "what another quest pays" for plain Thick Leather: it's a material, from anywhere
                    put(v, i, "x:%d:%s:" % (want, b[2]), "count")
                elif b[0] in "xvo" and int(re.match(r"\d+", b[1])[0]) != want:
                    b[1] = re.sub(r"^\d+", str(want), b[1])
                    put(v, i, ":".join(b), "count")
    mark(r, "used" if changed["count"] > before else "right", "quest line (count)" if changed["count"] > before else "the rebuilt quest data has this number")

FIX = {  # from 2-notes (data), 4-quests, 6-elites, 6-dungeon-quests, 1-web: what the quest's own text wants
    3823: [("Firegut Ogre", 7)], 380: [("Night Web Spider", 8)], 764: [("Venture Co. Supervisor", 6)], 5542: [("Plaguehound", 5)], 92457: [("Mana Echo", 8)], 96137: [("Black Ravager", 7)],
    1025: [("Foulweald Ursa", 2), ("Foulweald Totemic", 10)], 95791: [("Captain Dreadrise", 1)], 95108: [("Deadwood Death Mystics", 2)],
}
for qid, list_ in FIX.items():
    for what, n in list_:
        assert set_count(qid, what, n), (qid, what)
for _, v in sides(93362):  # three kinds of flower; the third was called after the first
    for i, new in enumerate(("Rowdy Rose", "Terrible Tulip", "Malevolent Marigold")):
        b = parts(v)[i].split(":")
        b[1] = re.sub(r"^\d+(~\d+)?", str((4, 4, 20)[i]), b[1])
        b[2] = new
        put(v, i, ":".join(b), "count")
for _, v in sides(4244):  # an engineer's part, not 33 machines
    for i, p in enumerate(parts(v)):
        if "Mithril Casing" in p:
            put(v, i, "x:1:Mithril Casing:", "count")
for _, v in sides(5212):  # inside Stratholme: no place outside
    for i, p in enumerate(parts(v)):
        put(v, i, re.sub(r"^i:(\d+)\*1:", r"i:\1:", p), "count")

for r in rows("6-elites"):
    if r["field"] == "count":
        m = re.match(r"1 kill of (.+?) \(npc (\d+)\)", r["value"]) or re.match(r"1 (.+?) \(npc (\d+)\)", r["value"])
        if not m:
            mark(r, "right", "the rebuilt quest data has this number")
            continue
        did = False
        for _, v in sides(r["id"]):
            for i, p in enumerate(parts(v)):
                b = p.split(":")
                hit = norm(b[2]) == norm(m[1]) or (len(b) > 4 and "#" + m[2] in re.split(r"(?=#)", b[4].split("/")[0]) and b[0] == "i") or (b[0] == "i" and len(parts(v)) == 1)
                if hit and b[0] in "ik":
                    c = re.match(r"^(\d+)(?:~\d+)?((?:\*\d+)?)(!?)$", b[1])
                    if c and b[0] == "i" and int(c[1]) > 3:
                        continue
                    new = "1%s!" % c[2]
                    if b[1] != new:
                        b[1] = new
                        put(v, i, ":".join(b), "one")
                        did = True
        mark(r, "used" if did else "right", "quest line (one kill)" if did else "the rebuilt quest data has this number")

# where a circle or a stone starts the fight
for r in rows("4-gaps"):
    if r["field"] == "objective_use":
        m = re.search(r"at (\d{4}),([\d.]+),([\d.]+)", r["value"])
        did = has = False
        for _, v in sides(r["id"]):
            for i, p in enumerate(parts(v)):
                b = p.split(":")
                if len(b) > 3 and re.match(r"\d{4},", b[3]):
                    has = True
                elif m and b[0] in "kioe" and not has:
                    while len(b) < 4:
                        b.append("")
                    b[3] = "%s,%d,%d" % (m[1], round(float(m[2]) * 10), round(float(m[3]) * 10))
                    put(v, i, ":".join(b), "place")
                    did = True
                    break
        mark(r, "used" if did else "right", "quest line (where to use it)" if did else "the place is in the quest line")

# raid quests of a giver who serves both sides: only the Horde had them
for r in rows("3-level60"):
    if r["field"] == "side":
        i = int(r["id"])
        if i in H and i not in A:
            A[i] = list(H[i])
            changed["side"] += 1
        mark(r, "used", "both sides have the quest now")


# ------------------------------------------------------------------------------------------------------------------
# 2. Holes: who starts a quest, inside which dungeon
# ------------------------------------------------------------------------------------------------------------------
STARTS = {}  # quest -> { who = [names], npc = [ids], item, door, m, x, y }
GAPS = ("1-gaps-38-47", "2-gaps", "3-gaps", "4-gaps")


def start(qid, **kw):
    e = STARTS.setdefault(int(qid), dict(who=[], npc=[]))
    for k in ("who", "npc"):
        for x in kw.pop(k, []) or []:
            if x and x not in e[k]:
                e[k].append(x)
    for k, x in kw.items():
        if x and not e.get(k):
            e[k] = x


def read_start(r):
    v, door = r["value"].replace("starts from an item, nobody gives it: ", ""), door_of(r["value"])
    kw = {}
    if door:
        kw["door"] = door
    m = re.search(r"(\d{4}), ?(\d+(?:\.\d+)?), ?(\d+(?:\.\d+)?)", v)
    if m and not door:
        kw.update(m=int(m[1]), x=float(m[2]), y=float(m[3]))
    m = re.search(r"\bitem (?:(\d+) )?([A-Z][^#@(:]*?)(?: ?#(\d+)| drops| from| is in|:|,|$)", v) or re.search(r"\bthe (Ship Schedule)#(\d+)()", v)
    if m:
        kw["item"] = m[2].strip()
    who = re.findall(r"([A-Z\"][A-Za-z'\" .-]+?)#(\d+)", re.sub(r"^.*?(?:drops from|which in|which|: )", "", v, count=1) if "drops from" in v or "starts from the item" in v else v)
    kw["npc"] = [int(n) for q, n in who if q.strip(" ,") != kw.get("item")][:6]
    names = [n.strip(" ,") for n, _ in who]
    if not names:
        m = re.search(r" from (?:a )?(.+?) \((?:kill|on the ground)\)", v)
        if m:
            names = [x for x in re.split(r", | and (?=\d)", m[1]) if not re.match(r"\d", x)]
        elif re.match(r"[A-Z][^(,:]+ \((?:talk|click)\)", v):
            names = [re.match(r"([^(]+) \(", v)[1]]
        else:
            names = [x.strip() for x in re.findall(r"(?:: |\| )([A-Z][A-Za-z' -]+?)(?: [\d.]+%)?: \d{4},", v)]
    kw["who"] = [n for n in names if n != kw.get("item")][:3]
    return kw


def in_parts(v):  # is the work itself done inside, with nothing to go to out here?
    return bool(parts(v)) and not re.search(r":\d{4},\d+,\d+", v[PARTS])


def tie(qid, door, what="door"):
    did = False
    for _, v in sides(qid):
        if door and not v[DOOR] and in_parts(v):
            v[DOOR] = str(door)
            if "d" not in v[FLAGS]:
                v[FLAGS] = "d" + v[FLAGS] if "e" not in v[FLAGS] else v[FLAGS].replace("e", "ed", 1)
            changed[what] += 1
            did = True
    return did


NEVER = range(98910, 98920)  # the sides are mixed up in the data
for f in GAPS:
    for r in rows(f):
        g, fl, v = sides(r["id"]), r["field"], r["value"]
        if (r["file"], r["line"]) in LEDGER:
            continue
        if int(r["id"]) in NEVER:
            mark(r, "out", "quests 98910 to 98919: the two sides are mixed up in the data")
        elif "Craftsman's Writ" in r["name"] or "Sealed" in v and "Writ" in v:
            pass  # (writs: tools/research_step5.py)
        elif not g:
            mark(r, "out", "the quest isn't in the data for either side")
        elif fl == "xp":
            if all("x" in q[FLAGS] for _, q in g) and "no XP" not in v:
                mark(r, "right", "the real XP is in the quest line")
            else:
                mark(r, "right", "a level 60 quest: counts as no XP for leveling")
        elif r["sure"] == "no":
            mark(r, "out", "hearsay: one player or page, nothing behind it")
        elif fl.startswith("giver") and fl != "giver inside":
            if any(q[7] for _, q in g) and "starts from" not in v and "item" not in v:
                mark(r, "right", "the giver is in the quest line")
                continue
            kw = read_start(r)
            if any(q[7] for _, q in g):
                mark(r, "right", "the spot is in the quest line")
            elif kw.get("who") or kw.get("item") or kw.get("door"):
                start(r["id"], **kw)
                tie(r["id"], kw.get("door"))
                mark(r, "used", "Data/QuestNotes.lua: what starts it (zone page, dungeon page, box)")
            else:
                start(r["id"], how=short(sentence(tidy(v, int(r["id"])))))
                mark(r, "used", "Data/QuestNotes.lua: what starts it (zone page, dungeon page, box)")
        elif fl in ("objective", "handin"):
            d = door_of(v)
            if tie(r["id"], d if "inside" in v else None):
                mark(r, "used", "quest line (tied to its dungeon)")
            elif d and any(q[DOOR] == str(d) for _, q in g):
                mark(r, "right", "the quest is tied to that dungeon")
            elif fl == "handin" and any(q[8] for _, q in g) or fl == "objective" and any(re.search(r":\d{4},\d+,\d+", q[PARTS]) for _, q in g):
                mark(r, "right", "the place is in the quest line")
            elif "Hyjal Summit" in v or "Barrow Deeps" in v or "battleground" in v.lower() or "Darkspear Islands" in v or "Alterac Valley" in v:
                mark(r, "right", "a raid or battleground: the planner leaves it out")
            elif "inside" in v:
                mark(r, "used", "Data/QuestNotes.lua: who to look for inside")
                r["say"] = True
            else:
                r["say"] = True

# ------------------------------------------------------------------------------------------------------------------
# 3. Advice on the step
# ------------------------------------------------------------------------------------------------------------------
NOTES = collections.defaultdict(list)  # quest -> [(when, text)]


def say(r, when, text, where="Data/QuestNotes.lua: advice on the step"):
    i = int(r["id"])
    if not sides(i):
        mark(r, "out", "the quest isn't in the data for either side")
        return
    if (when, text) not in NOTES[i]:
        NOTES[i].append((when, text))
    mark(r, "used", where)


for f in GAPS:
    for r in rows(f):
        if (r["file"], r["line"]) in LEDGER and LEDGER[(r["file"], r["line"])][0] != "used" or int(r["id"]) in NEVER or "Craftsman's Writ" in r["name"]:
            continue
        fl, v, i = r["field"], r["value"], int(r["id"])
        state = LEDGER.get((r["file"], r["line"]))
        if fl.endswith(" inside"):  # "Kharan Mighthammer #9021: in a cell in the hallway close to the entrance"
            m = re.match(r"(?:\[DNT\] Kill Credit: )?(.+?) #\d+: (.+)$", v)
            t = m[2]
            say(r, "h" if fl.startswith("handin") else "g" if fl.startswith("giver") else "d", short(sentence(tidy(m[1], i) + ": " + tidy(t, i))), "Data/QuestNotes.lua: where it is inside")
        elif state is None:  # an objective without a place: words are all there is
            if any(w == "d" and t.startswith("*") for w, t in NOTES[i]):
                mark(r, "used", "Data/QuestNotes.lua: advice on the step")
                continue
            v = re.sub(r"^(?:item \d+ )?(.+?)(?: #\d+)?: \1: ?", r"\1: ", v)
            v = re.sub(r"(?: ?[@#]\d+| \(Classic number\)|, \d+ (?:spots?|spawn points))", "", re.sub(r"^item \d+ ", "", v)).replace(" drops from ", " drops from ").replace(" at inside", " inside")
            say(r, "d" if fl == "objective" else "h", short(sentence(tidy(re.sub(r"\(x\d+ seen\)", "", v), i))))

ADVICE = ("1-web-38-47", "2-notes", "3-tips", "4-quests", "9-tips-1-35", "9-fills", "3-hyjal", "6-elites", "6-dungeon-quests", "3-level60", "8-classes")
for f in ADVICE:
    for r in rows(f):
        fl = r["field"]
        if r["kind"] != "quest" or (r["file"], r["line"]) in LEDGER or fl in ("dungeon", "starts inside", "xp"):
            continue
        if int(r["id"]) in NEVER:
            mark(r, "out", "quests 98910 to 98919: the two sides are mixed up in the data")
            continue
        if fl == "giver_item" or fl == "giver" and f == "8-classes":
            if r["sure"] == "no":
                mark(r, "out", "hearsay: one player or page, nothing behind it")
            elif not sides(r["id"]):
                mark(r, "out", "the quest isn't in the data for either side")
            else:
                m = re.search(r"\b(?:item \d+ )([A-Z][^,.]*?)(?:, given| is what| comes| is a|$)", r["value"])
                start(r["id"], item=m[1].strip() if m else None)
                say(r, "g", short(sentence(re.sub(r"^item \d+ (?:is|comes)", "It" + ("'s" if " is " in r["value"][:14] else " comes"), tidy(r["value"], int(r["id"]))).replace("It's what", "Starts from what").replace("Item 1", "Item 1"))))
            continue
        if fl == "data" or fl == "count" and int(r["id"]) in FIX or fl == "count" and int(r["id"]) == 93362:
            mark(r, "used", "quest line (count)")
            if fl == "data":
                continue
        if fl in ("xp_note",):
            mark(r, "out", "hearsay: one player or page, nothing behind it")
            continue
        if fl in ("fixed",):
            mark(r, "right", "says a fault of the quest is gone: nothing to warn of")
            continue
        when, text = note(r)
        if when:
            say(r, when, text)
        elif (r["file"], r["line"]) not in LEDGER:
            mark(r, "right" if "another row" in text else "out", text)
for f in ("4-quests", "1-web-38-47"):
    for r in rows(f):
        if r["field"] == "xp" and r["kind"] == "quest":
            g = sides(r["id"])
            mark(r, "right" if g and all("x" in q[FLAGS] for _, q in g) else "out", "the real XP is in the quest line" if g else "the quest isn't in the data for either side")
for r in rows("6-dungeon-quests"):
    if r["field"] == "dungeon":
        d = door_of(r["value"].split(" (side")[0])
        assert d, r
        if tie(r["id"], d):
            mark(r, "used", "quest line (tied to its dungeon)")
        else:
            start(r["id"], door=d)
            mark(r, "used", "Data/QuestNotes.lua: starts in there (dungeon page)")
    elif r["field"] == "starts inside":
        if not sides(r["id"]):
            mark(r, "out", "the quest isn't in the data for either side")
            continue
        door = next((int(q[DOOR]) for _, q in sides(r["id"]) if q[DOOR]), None) or STARTS.get(int(r["id"]), {}).get("door")
        m = re.match(r"item \d+ (.+?) from (.+)$", r["value"])
        who = [x.strip() for x in re.split(r",", re.sub(r"#\d+", "", m[2]))][:3] if m else [re.sub(r" \((?:npc|object) \d+\).*", "", r["value"])]
        npc = [int(x) for x in re.findall(r"(?:#|npc )(\d+)", r["value"])][:6]
        start(r["id"], door=door, who=who, npc=npc, item=m[1] if m else None)
        mark(r, "used", "Data/QuestNotes.lua: starts in there (dungeon page)")

# ------------------------------------------------------------------------------------------------------------------
# 4. What the advice means for the plan
# ------------------------------------------------------------------------------------------------------------------
PLAN = {}
SKIP = [1707, 4283, 1203, 116, 129, 98418, 93685, 93686, 3764, 3761, 3785, 3786, 97821 * 0]
LESS = [95033, 3520, 90, 1058, 146, 5048, 5049, 168, 98815, 1101, 6135, 6136, 2937, 96772 * 0]
SOLO = {852: 19, 876: 20, 885: 25, 5151: 32, 1151: 33, 5088: 30, 98: 33, 181: 31, 6481: 21, 6284: 23, 180: 24, 34: 23, 7816: 48, 2870: 45, 3062: 49, 1169: 43, 98028: 20, 99156: 12, 95991: 42, 95992: 42, 628: 40, 7603: 55, 4301: 55, 98326: 9, 630: 50}
GROUP = {4021: 2, 898: 2, 3513: 5, 97003: 2, 97005: 2, 1150: 3, 4904: 2, 55: 2, 253: 3, 228: 3, 6283: 2, 1089: 3, 219: 3, 169: 3, 249: 2, 857: 3, 2994: 3, 7862: 5, 3463: 2, 2969: 2, 4182: 2, 1172: 2, 1173: 3, 1424: 2, 608: 2, 348: 3, 8551: 3, 8554: 4,
         684: 3, 685: 3, 679: 3, 680: 3, 644: 3, 652: 3, 504: 2, 202: 3, 762: 3, 7861: 3, 7846: 3, 7845: 3, 7847: 3, 7849: 3, 7850: 3, 7701: 3, 95427: 3, 95562: 3, 99258: 2, 94890: 3, 94768: 3, 667: 2, 5203: 2, 5156: 2, 4507: 3, 4022: 2, 4023: 2,
         86814: 2, 90813: 3, 91607: 3, 81790: 3, 6187: 5, 6148: 5, 5721: 5, 98293: 3, 639: 2, 92833: 3, 92169: 2, 96983: 3, 7846: 3, 717: 2, 793: 2, 656: 2}
MINUTES = {6661: 5, 99130: 30, 98197: 17, 98293: 25, 970: 60, 582: 50, 891: 30, 1083: 20, 2969: 6}
for i in SKIP:
    if i:
        PLAN[i] = dict(skip=True)
for i in LESS:
    if i:
        PLAN.setdefault(i, {})["less"] = True
for i, n in SOLO.items():
    PLAN.setdefault(i, {})["solo"] = n
for i, n in GROUP.items():
    PLAN.setdefault(i, {})["group"] = n
for i, n in MINUTES.items():
    PLAN.setdefault(i, {})["minutes"] = n
for i in NEVER:
    PLAN[i] = dict(skip=True)
PLAN = {i: p for i, p in PLAN.items() if sides(i)}

LIMITS = {}
for r in rows("4-needs"):
    if r["field"] == "gone_after_level":
        LIMITS.setdefault(int(r["id"]), {})["max"] = int(r["value"])
    elif r["field"] == "not_with_spell":
        LIMITS.setdefault(int(r["id"]), {})["no"] = int(re.match(r"\d+", r["value"])[0])
    elif r["field"] == "needs_spell":
        LIMITS.setdefault(int(r["id"]), {})["spell"] = int(re.match(r"\d+", r["value"])[0])
    else:
        continue
    mark(r, "used", "Data/QuestNotes.lua: who can take it (level, spell)")

# ------------------------------------------------------------------------------------------------------------------
# 5. Checked against the rebuilt data: skill, reputation, what comes first, XP, slow targets
# ------------------------------------------------------------------------------------------------------------------
SKILL = {"blacksmithing": 164, "leatherworking": 165, "alchemy": 171, "tailoring": 197, "engineering": 202, "enchanting": 333, "herbalism": 182, "mining": 186, "skinning": 393, "first aid": 129, "cooking": 185, "fishing": 356, "riding": 762}
for f in ("1-exact-needs-all-levels", "3-needs", "4-needs"):
    for r in rows(f):
        if (r["file"], r["line"]) in LEDGER:
            continue
        ok = bool(sides(r["id"]))
        for _, v in sides(r["id"]):
            q = Q(v)
            if "skill" in r["field"]:
                m = re.match(r"([A-Za-z ]+?) (\d+)", r["value"])
                ok = ok and "s%d>%s" % (SKILL[m[1].lower()], m[2]) in q.needs.split(",")
            elif "reputation" in r["field"]:
                ok = ok and any(n in q.needs for n in re.findall(r"-?\d+", r["value"])) and "r" in q.needs
            elif r["field"] == "only one of":
                ok = ok and all(i in q.excl.split(",") for i in re.findall(r"\d+", r["value"]) if i != r["id"])
            else:
                ok = ok and all(i in (q.any + "," + q.all).split(",") for i in re.findall(r"\((\d+)\)", r["value"]))
        assert ok, ("not in the quest data", r)
        mark(r, "right", "the quest line asks for exactly this")

for qid, n in ((1491, 2650), (92819, 675)):  # (what quest guides saw paid; the data had them without the dungeon's bonus)
    for _, v in sides(qid):
        if v[3] != str(n):
            v[3] = str(n)
            v[FLAGS] = v[FLAGS] + ("" if "x" in v[FLAGS] else "x")
            changed["xp"] += 1
for f in ("2-xp", "6-dungeon-xp", "9-dungeon-xp"):
    for r in rows(f):
        if r["field"] != "xp":
            mark(r, "right", "what the addon counted before: the real number replaced it")
            continue
        g = sides(r["id"])
        n = int(re.match(r"[\d,]+", r["value"])[0].replace(",", ""))
        if not g:
            mark(r, "out", "the quest isn't in the data for either side")
        elif r["id"] in ("1491", "92819"):
            mark(r, "used", "quest line (XP)")
        elif all(abs(int(v[3]) - n) <= max(50, n * 0.02) for _, v in g):
            mark(r, "right", "the real XP is in the quest line")
        elif all("x" in v[FLAGS] for _, v in g):
            mark(r, "right", "the quest line has a real number from a better source")
        else:
            r["bad"] = True
            mark(r, "right", "a level 60 quest: counts as no XP for leveling") if all(int(v[2]) >= 60 for _, v in g) else print("XP?", r["id"], r["name"], r["value"], g[0][1][3:5])


def slow(qid, what, npc=None):
    w = norm(what)
    for _, v in sides(qid):
        for p in parts(v):
            b = p.split(":") + ["", "", ""]
            a = norm(b[2])
            if a and (a == w or a in w or w in a) or w and w in norm(b[4]):
                return b
    return None


for f in ("1-slow-38-47", "2-slow", "3-time", "4-slow"):
    for r in rows(f):
        ids = [r["id"]] if r["kind"] == "quest" else re.findall(r"quest (\d+)", r["value"])
        what = re.split(r"[:#(]", r["value"])[0].strip() if r["kind"] == "quest" else r["name"]
        hit = next((b for b in (slow(i, what) for i in ids) if b), None)
        if hit and re.match(r"^\d+(~\d+)?\*\d+!?$", hit[1]):
            mark(r, "right", "the quest line has the places and the fights it takes")
        elif hit and re.match(r"^\d+", hit[1]):
            mark(r, "right", "the quest line has the fights it takes")
        else:
            mark(r, "out" if not any(sides(i) for i in ids) else "?", "the quest isn't in the data for either side")

# ------------------------------------------------------------------------------------------------------------------
# 6. Who kills you: elites near the way, guards of the other side
# ------------------------------------------------------------------------------------------------------------------
PEOPLE = set()  # whoever gives or takes a quest isn't a danger to you
FOES = collections.defaultdict(set)
for t in (A, H):
    for v in t.values():
        for n in re.findall(r"#(\d+)", v[7] + v[8]):
            PEOPLE.add(int(n))
PERILS = {}  # npc -> { name, lv, kind 1 elite 2 rare elite 3 boss 0 normal, side, spots [(m, x, y, spread)] }
RANK = {"elite": 1, "rare elite": 2, "boss": 3, "rare": 0, "": 0}
YARDS = {}  # a map's width in yards, for "57 yards out"
for m in re.finditer(r"\[(\d+)\] = \{ \d+, (-?[\d.]+), (-?[\d.]+)", open(os.path.join(HERE, "tests", "bounds.lua")).read()):
    YARDS[int(m[1])] = abs(float(m[2]) - float(m[3]))


def peril(r, npc, name, lv, kind, spots, side=None, where="Data/Perils.lua: warned of, planned around"):
    npc = int(npc or 0)
    if npc in PEOPLE and not side:
        mark(r, "out", "gives or takes quests: not somebody to be warned of")
        return
    e = PERILS.get(npc or name)
    if not e:
        PERILS[npc or name] = e = dict(name=name, npc=npc, lv=lv, kind=kind, side=side, spots=[])
    e["kind"] = max(e["kind"], kind)
    e["side"] = e["side"] or side
    for m, x, y, s in spots:
        if not any(p[0] == m and abs(p[1] - x) < 2.5 and abs(p[2] - y) < 2.5 for p in e["spots"]) and len(e["spots"]) < 6:
            e["spots"].append((m, x, y, s))
    mark(r, "used", where)


SPOT = re.compile(r"(\d{4}),(\d+(?:\.\d+)?),(\d+(?:\.\d+)?)(?: \((\d+) spots?\))?")
for r in rows("1-killers-38-47"):
    v = r["value"]
    if r["kind"] == "npc":
        lv = int(re.search(r"level (?:\d+-)?(\d+)", v)[1])
        side = "A" if "of the Alliance" in v else "H" if "of the Horde" in v else None
        head = v.split("; within")[0]
        spots = [(int(m), float(x), float(y), 3.0 if side else 2.0 if n and int(n) > 5 else 1.0) for m, x, y, n in SPOT.findall(head)]
        peril(r, r["id"], r["name"], lv, RANK["rare elite"] if "rare elite" in v else 1, spots, side)
GUARDS = []  # (map, x, y, yards, level, side, name)
for r in rows("5-travel"):
    if r["kind"] == "enemytown":
        side = "H" if r["field"].startswith("Horde") or "guards attack the Alliance" in r["field"] else "A"
        m = re.match(r"(\d{4}) ([\d.]+) ([\d.]+) ; (\d+) ; (\d+) ; (\d+)-(\d+)", r["value"])
        if not m:
            m2 = re.match(r"(\d{4}) ([\d.]+) ([\d.]+)", r["value"])
            if m2:
                GUARDS.append((int(m2[1]), float(m2[2]), float(m2[3]), 100, 55, side, r["name"]))
                mark(r, "used", "Data/Perils.lua: towns that attack you")
            else:
                mark(r, "?", "")
            continue
        GUARDS.append((int(m[1]), float(m[2]), float(m[3]), int(m[4]), int(m[7]), side, re.sub(r"^guards: ", "", r["name"])))
        mark(r, "used", "Data/Perils.lua: towns that attack you")
for r in rows("1-killers-38-47"):
    if r["kind"] == "place":
        v = r["value"]
        m = re.search(r"middle (\d{4}),([\d.]+),([\d.]+); (\d+) guards? up to level (\d+) \(([^,)]+).*?(\d+) yards out", v)
        side = "H" if "Horde" in r["name"] else "A"
        if not m:
            m = re.search(r"middle (\d{4}),([\d.]+),([\d.]+); (\d+) guards? up to level (\d+) \(([^,)]+)()", v)
        z, x, y, far = int(m[1]), float(m[2]), float(m[3]), int(m[7] or 30)
        w = YARDS.get(z, 4000)
        near = [g for g in GUARDS if g[0] == z and g[5] == side and ((g[1] - x) ** 2 + ((g[2] - y) / 1.5) ** 2) ** 0.5 / 100 * w < max(g[3], far) + 60]
        if near:
            mark(r, "right", "the same post, or one that covers it, is in 5-travel's list")
        else:
            GUARDS.append((z, x, y, far, int(m[5]), side, m[6]))
            mark(r, "used", "Data/Perils.lua: towns that attack you")
for r in rows("3-danger"):
    v = r["value"]
    m = re.match(r"(\d{4}),([\d.]+),([\d.]+) in .*?, (rare elite|elite|boss|rare)?,? ?level (\d+), seen (\d+) times there within (\d+)", v)
    assert m, v
    peril(r, r["id"], r["name"], int(m[5]), RANK[m[4] or ""], [(int(m[1]), float(m[2]), float(m[3]), min(9.0, float(m[7])))])
for r in rows("4-zones"):
    if r["field"] == "elite_at":
        v = r["value"]
        m = re.match(r"(\d{4}),([\d.]+),([\d.]+); level (?:(\d+)-)?(\d+); ([a-z ]+); hostile (.+?); seen on (\d+) spots(?:, up to ([\d.]+)%)?", v)
        assert m, v
        side = {"to Horde only": "A", "to Alliance only": "H"}.get(m[7])
        peril(r, r["id"], r["name"], int(m[5]), RANK.get(m[6].strip(), 1), [(int(m[1]), float(m[2]), float(m[3]), min(9.0, float(m[9] or 1)))], side)
for r in rows("5-travel"):
    if r["kind"] == "danger":
        v, fl = r["value"], r["field"]
        if fl.startswith("big one"):
            lv = int(re.match(r"\d+-(\d+)", v)[1])
            peril(r, r["id"], r["name"], lv, 1, [(int(a), float(b), float(c), 3.0) for a, b, c in re.findall(r"(\d{4}) ([\d.]+) ([\d.]+)", v)])
        elif "what stands along" in fl:
            other = "A" if fl.startswith("Horde") else "H"
            did = False
            m = re.search(r"elites within 45 yards: ([^;]+)", v)
            for n, lv, z, x, y in re.findall(r"([A-Z][^,]*?) (?:\d+-)?(\d+) at (\d{4}) ([\d.]+) ([\d.]+)", m[1] if m else ""):
                known = next((e for e in PERILS.values() if e["name"] == n), None)
                if not known:
                    PERILS[n] = known = dict(name=n, npc=0, lv=int(lv), kind=1, side=None, spots=[])
                if not any(p[0] == int(z) and abs(p[1] - float(x)) < 2.5 and abs(p[2] - float(y)) < 2.5 for p in known["spots"]) and len(known["spots"]) < 6:
                    known["spots"].append((int(z), float(x), float(y), 1.0))
                did = True
            m = re.search(r"other side's people within 60 yards: ([^;]+)", v)
            for n, lv, z, x, y in re.findall(r"([A-Z][^,]*?) (?:\d+-)?(\d+) at (\d{4}) ([\d.]+) ([\d.]+)", m[1] if m else ""):
                known = next((e for e in PERILS.values() if e["name"] == n), None)
                if not known:
                    PERILS[n] = known = dict(name=n, npc=0, lv=int(lv), kind=0, side=other, spots=[])
                if len(known["spots"]) < 6 and not any(p[0] == int(z) and abs(p[1] - float(x)) < 2.5 and abs(p[2] - float(y)) < 2.5 for p in known["spots"]):
                    known["spots"].append((int(z), float(x), float(y), 1.0))
                did = True
            mark(r, "used" if did else "right", "Data/Perils.lua: elites and the other side's people along that way" if did else "ordinary creatures: the walking map goes past their camps already")

# ------------------------------------------------------------------------------------------------------------------
# 7. Zones: levels, ways in, dangers, rares; mailboxes, stables, spirit healers
# ------------------------------------------------------------------------------------------------------------------
ZN = collections.defaultdict(list)  # map -> [(kind, side or "", text)]   kinds: way, care, rare, tip
PLACES = dict(Mailboxes=[], Stables=[], SpiritHealers=[])


def zone(r, m, kind, text, side="", where="Data/ZoneNotes.lua: the zone page"):
    if (kind, side, text) not in ZN[int(m)]:
        ZN[int(m)].append((kind, side, text))
    mark(r, "used", where)


for r in rows("5-travel"):
    v, k, fl = r["value"], r["kind"], r["field"]
    if (r["file"], r["line"]) in LEDGER:
        continue
    if k in ("mailbox", "graveyard", "stable"):
        m = re.match(r"(\d{4}) ([\d.]+) ([\d.]+)", v)
        if not m:
            mark(r, "out", "unknown: no page or data has the spot; the addon notes it at the first death there")
            continue
        e = [int(m[1]), float(m[2]) / 100, float(m[3]) / 100]
        if k == "stable":
            e += [r["name"], fl.split("side ")[1]]
        PLACES[dict(mailbox="Mailboxes", graveyard="SpiritHealers", stable="Stables")[k]].append(e)
        mark(r, "used", "Data/Places.lua: " + dict(mailbox="mailboxes (nearest one, zone map)", graveyard="spirit healers (zone map)", stable="stable masters (nearest one, zone map)")[k])
    elif k == "pass":
        maps = []
        for z in re.findall(r"\b(1[4]\d\d|2482|2548|2652|2521) ", v):
            if int(z) not in maps:
                maps.append(int(z))
        t = r["name"].replace(" (new)", "")
        say_ = {"Theramore - Gadgetzan, the old way": "The way over the Great Lift takes about 21 minutes on foot; the coast road south of the marsh about 12.", "Stranglethorn - Duskwood (Horde to the Swamp and Blasted Lands)": "Horde to the Swamp of Sorrows: zeppelin to Grom'gol, over the bridge, around Darkshire, through Deadwind Pass. About 13 minutes from Orgrimmar to Stonard."}
        text = say_.get(r["name"]) or t + ": " + fl + "."
        for z in ([maps[0], maps[-1]] if len(maps) > 1 else maps) or [1434, 1435]:
            zone(r, z, "way", text, "H" if "Horde to" in r["name"] else "", "Data/ZoneNotes.lua (zone page); the walking map knows the way")
    elif k == "danger":
        z = {"Thunder Bluff lifts, Undercity lifts": [1456, 1458], "Thousand Needles": [1441], "Hillsbrad and Silverpine": [1424, 1421], "Silverpine Forest near Pyrewood Village": [1421], "Tarren Mill for the Alliance": [1424], "Duskwood": [1431], "Dustwallow coast": [1445]}.get(r["name"])
        texts = {"Thunder Bluff lifts, Undercity lifts": "Wait for the lift to stop: falling kills more people here than any creature.", "Thousand Needles": "Four in ten deaths here are falls off the mesas.", "Hillsbrad and Silverpine": "A third of the deaths here are falls: mind the cliffs.",
                 "Silverpine Forest near Pyrewood Village": "A Son of Arugal, level 25 elite, walks near Pyrewood Village at night.", "Tarren Mill for the Alliance": "The guards of Tarren Mill kill whoever comes close: the way to Dalaran runs west of it.",
                 "Duskwood": "Stitches, 35 elite, walks from Raven Hill to Darkshire. Mor'Ladim, 35 elite, walks the cemetery at Raven Hill.", "Dustwallow coast": "Coral Sharks of 46 and 47, elite, swim in the deep water off the coast."}
        if z:
            for q in z:
                zone(r, q, "care", texts[r["name"]], "A" if "for the Alliance" in r["name"] else "")
        else:
            mark(r, "used", "Core/Loop.lua: danger outdoors counts a fifth more since Dec 1")
    elif k == "cave":
        mark(r, "out", "8 of the 17 checked entrances were right: the list can't be trusted")
    elif k == "walk":
        mark(r, "right", "measured on our own walking map: the planner and the arrow use the map itself")
        r["walk"] = True
    elif k == "wrong":
        mark(r, "used", {"352": "Data/FlightMasters.lua", "931": "Data/FlightMasters.lua", "12617": "Data/FlightMasters.lua", "12636": "Data/FlightMasters.lua"}.get(r["id"], "Core/Flight.lua GATES" if "GATES" in fl else "Core/Loop.lua L.BOATS" if "boat" in fl else "walking map baked again (built.txt)" if "pier" in fl else "walking map baked again with Forever's map frames"))
    elif k == "flightlink":
        mark(r, "right" if "all other" in r["name"] else "used", "the other links agree" if "all other" in r["name"] else "Data/Flights.lua")
    elif k == "flightmaster":
        if r["id"]:
            mark(r, "used", "Core/Loop.lua L.BOATS: druids fly home from Moonglade")
        elif "Tidegear" in r["name"]:
            mark(r, "out", "nobody has seen it used")
        else:
            mark(r, "right", "no flight master there, and none in our list")
    elif k == "dock" or k == "route":
        mark(r, "used" if "trouble" not in fl else "used", "Core/Loop.lua L.BOATS" if "trouble" not in fl else "Core/Loop.lua: what to do when no ship comes")
    elif k == "portal":
        n = r["name"]
        if "Rut'theran" in n:
            mark(r, "used", "walking map (built.txt)")
        elif "Skyborne" in n:
            mark(r, "used", "Core/Loop.lua L.BOATS (portal, Skyborne only)")
        elif "docks and zeppelin" in n:
            mark(r, "right", "gone since Nov 6: nothing of ours sends anybody there")
        elif "Purple Parlor" in n:
            zone(r, 1416, "tip", "The portal at 14.4, 57.5 in Dalaran leads up to the Purple Parlor.")
        elif "Mage" in n:
            mark(r, "used", "Data/ClassFacts.lua: portal trainers, with the levels")
        else:
            zone(r, 2482, "way", "Engineers of 300 build a transporter to Mount Hyjal at level 60.")
    elif k == "rule":
        n = r["name"]
        if n == "Flight paths":
            mark(r, "right", "the planner talks to a flight master once, no other condition")
        elif "Frequent Flier" in n:
            mark(r, "used", "Core/Flight.lua: a fifth faster with that Legacy")
        elif "Winterspring Shrouding" in n:
            zone(r, 1452, "tip", "A Potion of Winterspring Shrouding hides you from the elites on the way to Hyjal for 10 minutes: Evie Whirlbrew in Everlook, 60.8, 37.8, from level 55.")
        elif n == "Mount Hyjal":
            zone(r, 2482, "care", "Die on the way in and you come back at Everlook: up to 2,300 yards to run.")
        elif n == "Barrow Deeps":
            zone(r, 2482, "tip", "Died in Barrow Deeps? The Fallen Warden near the Winterspring door sends your ghost to the Hyjal door.")
        else:
            mark(r, "out", "nobody knows for sure")
    elif k == "inn":
        if r["name"] == "all inns":
            mark(r, "right", "our inns agree")
        else:
            side = "A" if "Alliance" in r["name"] else "H"
            mark(r, "right", "the planner reads it from our own list of inns (checked)")
            r["inns"] = side
    elif k == "lift" or k == "city":
        mark(r, "used" if "lift" in fl else "right", "walking map (built.txt)" if "lift" in fl else "in our lists of trainers, bankers and inns, or read by the baker (places.py)")

for f in ("9-fills", "9-tips-1-35"):
    for r in rows(f):
        v, fl = r["value"], r["field"]
        if r["kind"] != "zone":
            continue
        z = int(r["id"]) if r["id"] else 0
        if r["sure"] == "no":
            mark(r, "out", "hearsay: one player or page, nothing behind it")
        elif fl == "rares":
            out = []
            for m in re.finditer(r"([A-Z][^;(]*?) (\d+)( elite)?(?:, leave it)? \(([\d.]+), ([\d.]+)\)", v):
                name = m[1].strip()
                e = next((p for p in PERILS.values() if p["name"] == name), None)
                if not e:
                    PERILS[name] = e = dict(name=name, npc=0, lv=int(m[2]), kind=2 if m[3] else 0, side=None, spots=[(z, float(m[4]), float(m[5]), 1.5)])
                out.append("%s %s%s (%s, %s)" % (name, m[2], " elite" if m[3] else "", m[4], m[5]))
            zone(r, z, "rare", ", ".join(out) + ".")
        else:
            t = {"respawn": {1443: "Centaur camps can stay empty for 10 minutes; the Magram come back faster.", 1446: "Sandfury trolls are back after about 5 minutes, the Deep Dwellers after about 10.", 1421: "Enemies in Beren's Peril take their time to come back."}.get(z)}.get(fl) or sentence(tidy(v))
            zone(r, z, "care" if fl == "danger" else "tip", t)
for r in rows("1-web-38-47"):
    if r["kind"] == "zone":
        t = {"danger": "Twilight's Shroud, 28.7, 43.8, has elite patrols of 45, and the way in from Kargath goes past it.", "flight": "No flight path in Powderfuse Port: the ship to Steamwheedle Port, from 80.6, 54.6, is the way out.", "respawn": None}[r["field"]]
        if t:
            zone(r, r["id"], "care" if r["field"] == "danger" else "way", t)
        else:
            mark(r, "right", "said by 9-fills already")
    elif r["kind"] == "world":
        mark(r, "used", "Core/Loop.lua: danger outdoors counts a fifth more since Dec 1")
for r in rows("2-notes"):
    if r["kind"] == "danger":
        if "Un'Goro" in r["name"]:
            zone(r, 1449, "care", "Devilsaurs and stegodons, elites of 52 to 56, walk the open jungle. King Mosh, 60, about 35, 36; Gruff, 57, about 38, 76.")
        else:
            zone(r, 1422, "care", "The guards of Chillwind Camp, 42.7, 84.0, attack you on the road from Alterac: keep to the far side.", "H")
    elif r["kind"] == "rule":
        if "Timbermaw" in r["name"]:
            zone(r, 1448, "tip", "Timbermaw Hold: 5 reputation for each Deadwood or Winterfall furbolg, 50 for five feathers or beads. Five Legashi horns in Azshara give 100.")
        else:
            mark(r, "used", "Core/Loop.lua: danger outdoors counts a fifth more since Dec 1")
for r in rows("3-tips"):
    if r["kind"] == "any":
        mark(r, "used" if "danger" in r["field"] else "right", "Core/Loop.lua: danger outdoors counts a fifth more since Dec 1" if "danger" in r["field"] else "the real XP is in the quest lines")
for r in rows("3-hyjal"):
    if r["kind"] == "zone":
        t = {"walk in from": ("way", "On foot from Everlook: south into Darkwhisper Gorge, elites of 58 to 60, and out into the Tainted Foothills at its far end. No key, no quest."), "the gorge forks": ("way", "The gorge forks three times: take the left cave at the fork, then the tunnel at 51.0, 83.7."),
             "no quest there": ("tip", "No quest here before level 54; most want 56 to 60."), "many of the quests": ("tip", "Many quests here pay no gold.")}
        hit = next((x for k_, x in t.items() if r["value"].startswith(k_)), None)
        if hit:
            zone(r, 2482, *hit)
        else:
            mark(r, "out", "hearsay: one player or page, nothing behind it")
    elif r["kind"] == "npc":
        mark(r, "right", "flight master or innkeeper is in our lists")
        r["npc"] = True
for r in rows("4-newzones"):
    v, fl = r["value"], r["field"]
    z = int(r["id"]) if r["id"].isdigit() and r["kind"] == "zone" else 0
    T = {"way_out_alliance": ("way", "A", "The ship from the east dock, 65.9, 83.5, goes to Dalaran every 5 minutes. The portal across from its dock there leads to Stormwind."), "way_out_horde": ("way", "H", "The ship from the west dock, 57.9, 80.9, goes to Skywatcher Plateau north of Thunder Bluff every 5 minutes."),
         "way_back": ("way", "", "You can take the ship back here any time."), "before_leaving": ("tip", "", "Set your hearthstone in the first city: until then it brings you back to the isle."), "needs_account": ("tip", "", "The end of the isle's story needs the Skyborne pack."),
         "sides": ("tip", "", "You choose a side here: Elaadrin Evengale, 66.6, 79.9, for the Alliance, Ayessa Dawnsinger, 59.1, 79.7, for the Horde."), "trainers": ("tip", "", "The trainers of the first village only teach up to level 6."),
         "together": ("tip", "", "Foul Matriarch and Aggressive Encroachment are in one cave, door at 38.3, 27.3."), "shortcut": ("tip", "", "Skyborne can glide from the hill near 46.5, 51.4 over the river to the village."),
         "way_in_alliance": ("way", "A", "On foot from Lakeshire: the road north, then right at the signpost, into the Bristle Hills. Farholde Keep in the southeast flies to Lakeshire, Morgan's Vigil and Thelsamar."),
         "way_in_horde": ("way", "H", "Ship from Steamwheedle Port in Tanaris to Powderfuse Port, then west to Rog'mar, which flies to Stonard, Kargath, Flame Crest and Hammerfall."), "opens_with_horde": ("way", "H", "Report to Rog'mar, from Commander Aggro'gosh in Grom'gol at 36, sends you here."),
         "help": ("tip", "", "The Twilight's Shroud line ends with an elite of 46: wait until 43 to 46. The arena line of the Horde is all elites, 41 to 45."), "way_in": ("way", "", "On foot from the south of Desolace, 60.5, 90.2, the Valley of Bones. No flight path inside: take the one in Desolace first."),
         "needs_reputation": ("tip", "", "Thirty quests here and in Desolace want Friendly with the Magram or the Gelkis: choose one and stay with it.")}
    if fl == "levels":
        mark(r, "used", "Data/ZoneNotes.lua: levels of the new zones")
    elif fl == "killer":
        for m in re.finditer(r"([A-Z][A-Za-z' -]+?),? \(?(rare elite |elite )?(\d+)", v):
            if not any(p["name"] == m[1].strip() for p in PERILS.values()) and z == 2521:
                PERILS[m[1].strip()] = dict(name=m[1].strip(), npc=0, lv=int(m[3]), kind=1, side=None, spots=[(2521, 42.7, 52.8, 1.0)])
        zone(r, z, "care", {2521: "Vulgara the Insatiable, 8 elite, on the hill at 42.7, 52.8: come from 43.1, 51.5.", 2548: "Gul'gash, 49 elite, on the east coast; Scaldaron, 43, in the southwest; Ghostmaw, 42, in the river; Krek the Noxious, 42, in the north; Old Rot-Chum, 42, on the south shore."}[z])
    elif fl == "elite_note":
        peril(r, r["id"], r["name"], 12, 1, [(1429, 50.0, 50.0, 20.0)]) if int(r["id"]) not in PERILS else mark(r, "used", "Data/Perils.lua")
        ZN[1429].append(("care", "", "Elmpaw, 12 elite, walks half of Elwynn."))
    elif fl in T and z:
        zone(r, z, *[T[fl][0], T[fl][2], T[fl][1]])
    elif fl == "danger":
        mark(r, "used", "Core/Loop.lua: danger outdoors counts a fifth more since Dec 1")
    elif fl == "xp":
        mark(r, "right", "the real XP is in the quest lines")
    elif fl == "buffs":
        mark(r, "right", "city buffs outside: nothing of ours promises them")
    elif fl == "needs":
        mark(r, "used", "Data/ClassMore.lua: free riding for paladins and warlocks")
LEVELS = {2482: (54, 60), 2521: (1, 12), 2548: (36, 47), 2652: (35, 45)}
for r in rows("4-zones"):
    if r["kind"] == "zone":
        mark(r, "used" if "levels" in r["field"] else "right", "Data/ZoneNotes.lua: levels of the new zones" if "levels" in r["field"] else "the quests are in the quest data (counted there)")
for r in rows("3-hubs"):
    ids = [int(x) for x in re.findall(r"\((\d{3,6})(?: [AH])?\)", r["value"])]
    miss = [i for i in ids if not sides(i)]
    if miss:
        mark(r, "right", "the planner builds this from the quest lines; not in the data: " + ", ".join(map(str, miss)))
    else:
        mark(r, "right", "the planner builds the same stop itself from the quest lines (all its quests are in them)")
for r in rows("3-level60"):
    if r["kind"] == "raid":
        mark(r, "used", "Data/DungeonFacts.lua: raids on the dungeon page")
    elif (r["file"], r["line"]) not in LEDGER:
        mark(r, "out", "about our data, not advice")

# ------------------------------------------------------------------------------------------------------------------
# 8. Dungeons
# ------------------------------------------------------------------------------------------------------------------
DF = collections.defaultdict(dict)
LOOT = collections.defaultdict(list)
DUNGEON = {"Blackrock Spire": "Lower Blackrock Spire"}
MIN = {"Alcaz Prison": (25, "20 to 30 minutes"), "Blackfathom Deeps": (49, "about 49 minutes"), "Blackrock Depths": (122, "about two hours for all 19 bosses"), "Excavation Site": (None, "19 minutes at the fastest"),
       "The Shaper's Terrace": (25, "20 to 30 minutes, with the crystals gathered before"), "Scarlet Monastery": (None, "15 to 22 minutes for the graveyard wing"), "Blackmaw Hold": (50, "40 to 70 minutes")}
for r in rows("6-dungeons") + rows("2-notes") + rows("3-tips") + rows("9-fills") + rows("9-checks") + rows("1-web-38-47") + rows("4-newzones"):
    n, v, fl = r["name"], r["value"], r["field"]
    if r["kind"] != "dungeon" or (r["file"], r["line"]) in LEDGER:
        continue
    d = DF[DUNGEON.get(n, n)]
    if r["sure"] == "no":
        mark(r, "out", "hearsay, or two sources that contradict each other")
        continue
    if n in ("every dungeon", "old dungeons"):
        w = {"entries an hour": "Data/DungeonFacts.lua: said on the page", "damage": "Data/DungeonFacts.lua: said on the page", "worth it": "Data/DungeonFacts.lua: said on the page"}.get(fl)
        mark(r, "used" if w else "right", w or ("Core/Loop.lua INSIDE is 60% already" if fl.startswith("kill x") else "the real XP is in the quest lines"))
        continue
    txt = "Data/DungeonFacts.lua: the dungeon page"
    if fl == "minutes":
        d["minutes"], d["long"] = MIN[n]
    elif fl == "bosses":
        d["bosses"] = sentence(tidy(v).replace("(friendly to the Alliance)", "(friends of the Alliance)"))
    elif fl == "danger" or fl == "keep":
        d["care"] = sentence(v)
    elif fl in ("needs", "before you can start", "crystals", "key"):
        t = {"The Shaper's Terrace": "15 power crystals of each colour from Un'Goro: all four panels, or the last boss doesn't come."}.get(n) or sentence(tidy(v))
        if n == "Alcaz Prison" and fl != "key":
            t = "Three short talks open it, at level 48: from Mathias Shaw in Stormwind, or Eitrigg in Orgrimmar."
        if n == "Alcaz Prison" and fl == "key":
            t = "Overseer Wrex, the second boss, drops the keys to the last two."
        d["needs"] = (d.get("needs", "") + " " + t).strip() if t not in d.get("needs", "") else d["needs"]
    elif fl == "way in":
        d["way"] = {"Blackmaw Hold": "Through the furbolg tunnel in northern Azshara, 38.4, 32.6. No key, no reputation.", "Alcaz Prison": "Swim north from Theramore; down the tower's stairs to the cellar. From Brackenwall along the coast, past elite naga."}.get(n) or sentence(tidy(v))
    elif fl == "worth it":
        d["worth"] = {"Blackfathom Deeps": "Best for night elves; for the others only with its quests in the log."}.get(n) or sentence(v)
    elif fl == "mount":
        d["mount"] = "You can ride inside."
    elif fl == "respawn":
        d["respawn"] = "Everything but the bosses is back after 2 hours."
    elif fl.startswith("quest xp in all"):
        mark(r, "right", "the page adds up what your own quests really pay")
        continue
    elif fl == "entrance checked":
        mark(r, "right", "the entrance is right")
        continue
    elif fl == "xp":
        mark(r, "out", "no page prints it quest by quest")
        continue
    elif fl in ("entrance", "door"):
        if n == "City of Dalaran":
            mark(r, "used", "ns.Doors (Data/Quests*.lua)")
        elif n == "Hall of Thanes":
            d["way"] = "Down behind the High Seat, then through Old Ironforge to 27.6, 47.8."
            mark(r, "used", txt)
        elif n in ("Barrow Deeps", "Hyjal Summit", "Onyxia's Lair"):
            m = re.match(r"(\d+) at ([\d.]+),([\d.]+)", v)
            d["door"] = (int(m[1]), float(m[2]), float(m[3]))
            mark(r, "used", "Data/DungeonFacts.lua: raids on the dungeon page")
        elif n == "Blackmaw Hold" or n == "The Shaper's Terrace":
            mark(r, "right", "the entrance is right")
        else:
            mark(r, "right", "three sources, three spots within 100 yards: ours is in the middle")
        continue
    elif fl in ("back entrance", "second entrance", "entrance from the other side", "wings"):
        if fl == "wings":
            for q in re.finditer(r"(north|west|east) ([\d.]+),([\d.]+)", v):
                d.setdefault("doors", []).append((1444, float(q[2]), float(q[3]), q[1].capitalize() + " wing"))
            d["needs"] = "The Crescent Key from Pusillin in the east wing opens north and west."
        else:
            m = re.match(r"(\d+) at ([\d.]+),([\d.]+)", v)
            label = {"back entrance": "Back door", "second entrance": "Service gate", "entrance from the other side": "From the Burning Steppes"}[fl]
            d.setdefault("doors", []).append((int(m[1]), float(m[2]), float(m[3]), label))
            if fl == "back entrance":
                d["doorsay"] = "The back door leads straight to the Obsidian Sentinel."
            if fl == "second entrance":
                d["doorsay"] = "The service gate to the undead side needs the Key to the City, from Magistrate Barthilas."
    else:
        assert False, r
    mark(r, "used", txt)
CLASSES = {"warriors": "WARRIOR", "paladins": "PALADIN", "shamans": "SHAMAN", "rogues": "ROGUE", "hunters": "HUNTER", "druids": "DRUID", "mages": "MAGE", "warlocks": "WARLOCK", "priests": "PRIEST", "casters": "MAGE WARLOCK PRIEST", "healers": "PRIEST DRUID SHAMAN PALADIN",
           "tanks": "WARRIOR PALADIN DRUID", "melee": "WARRIOR PALADIN ROGUE SHAMAN", "fighters": "WARRIOR PALADIN ROGUE SHAMAN HUNTER", "everybody": "ALL", "see in game": "ALL", "paladins who heal": "PALADIN"}
for r in rows("6-dungeon-loot"):
    v = r["value"]
    m = re.match(r"(.+?): (.+?)(?:; for (.+?))?$", v)
    where, what, who = m[1], m[2], m[3] or "everybody"
    if r["field"] == "drop":
        n, _, boss = where.partition(", ")
    else:
        q = int(re.search(r"\((\d+)\)", where)[1])
        dn = next((int(x[DOOR]) for _, x in sides(q) if x[DOOR]), None)
        n, boss = DOORS[dn - 1] if dn else None, "quest: " + re.sub(r" \(\d+\)", "", where)
        if not n:
            n = {2768: "Zul'Farrak", 7028: "Maraudon", 7067: "Maraudon", 709: "Uldaman", 2361: "Uldaman", 95264: "Alcaz Prison"}.get(q)
    if not n or n not in DOORS and n not in DF:
        n = next((x for x in DOORS if n and x in n), n)
    if not n:
        mark(r, "out", "its quest isn't tied to a dungeon")
        continue
    cl = set()
    for w in re.split(r", | from ", re.sub(r" from 40", "", who)):
        cl.update(CLASSES[w.strip()].split())
    LOOT[DUNGEON.get(n, n)].append((int(r["id"]), r["name"], boss, re.sub(r";.*see in game.*", "", what), " ".join(sorted(cl))))
    mark(r, "used", "Data/DungeonFacts.lua: gear for your class on the dungeon page")
for r in rows("3-level60"):
    if r["kind"] == "raid":
        DF[r["name"]]["way"] = {"Barrow Deeps": "10 players, 8 bosses, no key. Doors in Hyjal, in Winterspring and in Blackmaw Hold.", "Hyjal Summit": "20 players, 13 bosses, no key.", "Onyxia's Lair": "40 players, and everybody needs a Drakefire Amulet."}[r["name"]]

# ------------------------------------------------------------------------------------------------------------------
# 9. Trainers of the Horde and of the new maps
# ------------------------------------------------------------------------------------------------------------------
TRAIN = []
OLD = open(os.path.join(HERE, "Data", "ProfTrainers.lua"), encoding="utf-8").read()
RANKS = ["Apprentice", "Journeyman", "Expert", "Artisan"]
PROF = {"FirstAid": "First Aid"}
for r in rows("7-trainers"):
    v, prof = r["value"], PROF.get(r["field"], r["field"])
    if "teaches no rank" in v:
        listed = '"%s"' % r["name"] in OLD
        mark(r, "right", "teaches no rank: not in our list" if not listed else "teaches no rank: check_prof_trainers.py took him off")
        continue
    side = {"Alliance": "A", "Horde": "H", "both": "AH"}[re.search(r"side: (\w+)", v)[1]]
    ranks = "".join(str(RANKS.index(x) + 1) for x in re.search(r"ranks: ([A-Za-z, ]+?)(?:;|$)", v)[1].split(", ") if x in RANKS)
    m = re.search(r"map (\d+) \(([^)]+)\), ([\d.]+), ([\d.]+)", v)
    if not m:
        if r["name"] == "Annora":
            TRAIN.append((prof, r["name"], "Uldaman, inside", 1418, 0.446, 0.121, side, ranks))
            mark(r, "used", "Data/ProfTrainersMore.lua")
        else:
            mark(r, "out", "nobody knows where")
        continue
    if side == "A" and '"%s"' % r["name"] in OLD:
        mark(r, "right", "in our list already")
        continue
    TRAIN.append((prof, r["name"], m[2].replace(" Of ", " of ").replace("Swamp of sorrows", "Swamp of Sorrows"), int(m[1]), float(m[3]) / 100, float(m[4]) / 100, side, ranks))
    mark(r, "used", "Data/ProfTrainersMore.lua")
FIXES = {"Horde trainers": "Data/ProfTrainersMore.lua", "trainers on Forever's new maps": "Data/ProfTrainersMore.lua", "Runecloth Shoulders": "Data/ProfGuide.lua", "Mithril Head Trout": "Data/ProfGuide.lua", "Enchanting stops": "Data/ProfGuide.lua", "First Aid 290": "Data/ProfGuide.lua",
         "recipe sellers named": "Data/ProfGuide.lua: the Horde's sellers", "Tender Wolf Steak": "Data/ProfGuide.lua", "CampObjects": "Data/ProfGuide.lua", "RidingTrainers": "Data/Town.lua, Core/Road.lua", "paladins under 40": "Core/ProfGuide.lua", "Horde and Skyborne mount": "Core/Road.lua",
         "Thundering Exiles": "Data/GoldSpots.lua"}
for r in rows("7-fixes"):
    w = next((x for k, x in FIXES.items() if r["name"].startswith(k)), None)
    if w:  # (the others: tools/research_step5.py)
        mark(r, "used", w)

# ------------------------------------------------------------------------------------------------------------------
# 10. Classes
# ------------------------------------------------------------------------------------------------------------------
CHAIN = collections.defaultdict(list)
SPELLFIX = {"Cure Poison": "races", "Aquatic Form": "races", "Summon Incubus": "area", "Shadowguard": "area", "Dark Sacrifice": "area", "Summon Warhorse (Forsaken)": "new", "Summon Forsaken Charger": "new", "Study": "new"}
BOOKS, MOVED, KINDS = [], [], []
PETS, TEACH, PLANS = [], [], []
OLDPETS = open(os.path.join(HERE, "Data", "PetData.lua"), encoding="utf-8").read()
have = {(a, int(k), b) for a, k, b in re.findall(r'\{ "([^"]+)", (\d+), \d+, "([^"]+)"', OLDPETS)}
KAL = {1411, 1412, 1413, 1438, 1439, 1440, 1441, 1442, 1443, 1444, 1445, 1446, 1447, 1448, 1449, 1450, 1451, 1452, 1454, 1456, 1457, 2482, 2652}
for r in rows("8-classes"):
    k, n, v, fl = r["kind"], r["name"], r["value"], r["field"]
    if (r["file"], r["line"]) in LEDGER:
        continue
    if k == "petskill":
        m = re.match(r"(.+?) (\d+); pet level (\d+); beast (\d+)(?:-(\d+))?; at (\d+),([\d.]+),([\d.]+)(; elite or rare)?", v)
        if not m:
            m = re.match(r"(.+?) (\d+); pet level", v)
            mark(r, "right" if (m[1], int(m[2]), n) in have else "out", "in our list already" if (m[1], int(m[2]), n) in have else "no place known")
            continue
        e = (m[1], int(m[2]), int(m[3]), n, int(m[4]), int(m[5] or m[4]), int(m[6]) if m[6] else 0, float(m[7]) if m[7] else 0, float(m[8]) if m[8] else 0, "elite or rare" if m[9] and "elite" in m[9] else "")
        if not e[6]:
            mark(r, "right" if (e[0], e[1], n) in have else "out", "in our list already" if (e[0], e[1], n) in have else "no place known")
            continue
        TEACH.append(e)
        mark(r, "used", "Data/ClassFacts.lua: who teaches your pet what")
    elif k == "questspell":
        if fl == "chain begins":
            m = re.match(r"(\w+), level (\d+): quest (\d+) (.+?) from (.+?) (\d{4}),([\d.]+),([\d.]+)", v)
            if not m:
                mark(r, "?", v[:80])
                continue
            CHAIN[int(r["id"])].append((int(m[3]), m[4], m[5], int(m[6]), float(m[7]), float(m[8])))
            mark(r, "used", "Data/ClassFacts.lua: where a class quest line starts (arrow)")
        elif fl == "level":
            mark(r, "out", "three sources, three levels: the game says it")
        elif n == "Desperate Prayer":
            mark(r, "used", "Data/ClassMore.lua (Rohan in Ironforge: 9-checks)")
        else:
            mark(r, "used", "Data/ClassMore.lua (corrects Data/QuestSpells.lua)")
    elif k == "item":
        m = re.search(r"(Alliance|Horde); (.+?)(?:, naga.*)?$", v)
        BOOKS.append((n, m[1][0], tidy(m[2])))
        mark(r, "used", "Data/ClassFacts.lua: the mage's library books")
    elif k == "trainer":
        if fl == "missing":
            m = re.match(r"(\w+) (\d+),([\d.]+),([\d.]+) (\w+)", v)
            KINDS.append((m[1], int(m[2]), float(m[3]), float(m[4]), n, m[5]))
            mark(r, "used", "Data/ClassFacts.lua: portal and demon trainers")
        elif fl in ("moved", "second spot"):
            m = re.search(r"(\d{4}),([\d.]+),([\d.]+)", v)
            MOVED.append((n, int(m[1]), float(m[2]), float(m[3]), fl == "second spot"))
            mark(r, "used", "Data/ClassFacts.lua: where they stand now")
        elif fl == "faction":
            mark(r, "right", "changes nothing for players")
        elif fl == "who":
            mark(r, "used", "Data/ClassMore.lua: free riding for paladins and warlocks")
        elif n == "Teleports and portals":
            mark(r, "used", "Data/ClassFacts.lua: portal trainers, with the levels (9-checks agrees)")
        else:
            mark(r, "out", "hearsay: not to be used until seen")
    elif k == "class":
        mark(r, "right" if fl == "classes" else "out", "the game says your class: nothing of ours limits it" if fl == "classes" else "nobody knows")
    elif k == "pet":
        if fl == "find":
            m = re.match(r"(.+?), level ([\d-]+) (rare elite|rare|elite); (.+?); attack speed ([\d.]+ seconds|unknown); (?:knows (.+?); )?(new in Forever; )?at (\d+),([\d.]+),([\d.]+)", v)
            if not m:
                m = re.match(r"(.+?), level ([\d-]+) (rare elite|rare|elite); (.+?); attack speed ([\d.]+ seconds|unknown);()()(?:.*?)at (\d+),([\d.]+),([\d.]+)", v)
            lo, _, hi = m[2].partition("-")
            why = []
            if m[5] != "unknown":
                why.append("attacks every %s" % m[5].replace(" seconds", " seconds"))
            if m[6] and "nothing" not in m[6]:
                why.append("knows " + m[6])
            PETS.append((n, m[1], int(lo), int(hi or lo), int(m[8]), None if "unknown" in m[4] or "not given" in m[4] else m[4], "%s %s %s%s" % ("an" if m[3] == "elite" else "a", m[3], m[1].lower(), ": it " + " and ".join(why) if why else ""), float(m[9]), float(m[10]), int(r["id"])))
            mark(r, "used", "Data/ClassFacts.lua: pets worth taming")
        elif fl in ("look and speed", "rank and speed", "skills"):
            mark(r, "used", "Data/ClassMore.lua: look and speed of pets we had")
        elif fl == "training points" or fl == "note":
            mark(r, "used", "Data/ClassMore.lua: what training costs (pets page)")
        else:
            mark(r, "right", "no beast of ours claims to teach them")
    elif k == "talents":
        if fl == "name":
            mark(r, "right", "the plan uses the tree's own name")
        elif n.endswith(" B"):
            mark(r, "out", "a second opinion for a spec that has its plan: one each keeps it simple")
        else:
            order = [(m[1], int(m[2])) for m in re.finditer(r"([A-Z][A-Za-z':,\- ]*?) (\d)(?:, | \()", v.split(" (rank to reach")[0] + " (")]
            src = re.search(r"from ([^;]+?)(?: via kami-labs|, Dec|;)", v)[1]
            PLANS.append((r["id"], n, src, order))
            mark(r, "used", "Data/ClassFacts.lua: talent plan")
    elif k == "buttons":
        if r["sure"] == "no":
            mark(r, "out", "sources contradict each other: look in the game")
        else:
            mark(r, "used", "Data/PressGuideMore.lua")
    elif k == "patch":
        mark(r, "out" if "1.60.2" in n else "right", "not live yet: the Tuesday check watches for it" if "1.60.2" in n else "changes numbers the addon reads from the game itself")
    else:
        mark(r, "?", "")
for r in rows("9-fills") + rows("9-tips-1-35"):
    if r["kind"] == "buttons":
        mark(r, "used", "Data/PressGuideMore.lua")
    elif r["kind"] == "patch":
        mark(r, "right", "changes numbers the addon reads from the game itself")
    elif r["kind"] == "npc":
        mark(r, "out", "hearsay: one player or page, nothing behind it")
for r in rows("9-checks"):
    k, fl = r["kind"], r["field"]
    if (r["file"], r["line"]) in LEDGER:
        continue
    if fl.startswith("checked against"):
        mark(r, "right", "a second source for a fact counted in its own file")
    elif k == "questspell":
        mark(r, "used", "Data/ClassMore.lua (Desperate Prayer from Rohan)")
    elif k == "trainer":
        mark(r, "used", "Data/ClassFacts.lua: portal trainers, with the levels")
    elif k == "quest":
        mark(r, "right", "the quest line has the careful number" if "xp" in fl else "left out of the plan" if r["id"] == "98914" else "the quest line has 7")
    elif k == "zone":
        mark(r, "used", "Core/Loop.lua: danger outdoors counts a fifth more since Dec 1")
    elif k == "writ":
        pass  # (writs: tools/research_step5.py)
    elif k == "patch":
        mark(r, "right", "about the sources, nothing to build")
    elif k == "buttons":
        mark(r, "out", "nobody knows for sure: look in the game")
STEP5 = {}  # (tools/research_step5.py, called from main: it writes its own files and decides on its own rows)

for r in rows("6-elites"):
    if r["kind"] == "rule":
        mark(r, "used", "Core/Loop.lua: how many players an elite quest wants at your level")

# ------------------------------------------------------------------------------------------------------------------
# 11. Writing it down
# ------------------------------------------------------------------------------------------------------------------
HEAD = "-- GENERATED by tools/research.py from research/findings (Dec 28, 2026; every fact's source is there). Do not edit by hand.\n"


def write(name, body):
    path = os.path.join(HERE, "Data", name)
    text = HEAD + body
    if not os.path.exists(path) or open(path, encoding="utf-8").read() != text:
        open(path, "w", encoding="utf-8").write(text)


def save_quests():
    for f, t in (("Quests.lua", A), ("QuestsHorde.lua", H)):
        out, seen, block = [], set(), False
        for line in TEXT[f].split("\n"):
            m = re.match(r'\[(\d+)\]="(.*)",$', line)
            if line.startswith("ns.QuestLines = {"):
                block = True
            if block and m and int(m[1]) in t:
                i = int(m[1])
                seen.add(i)
                out.append('[%d]="%s",' % (i, "^".join(t[i]).rstrip("^")))
            else:
                if block and line == "}":
                    for i in sorted(set(t) - seen):
                        out.append('[%d]="%s",' % (i, "^".join(t[i]).rstrip("^")))
                    block = False
                out.append(line)
        text = "\n".join(out).replace('{ "City of Dalaran", 1416, 0.080, 0.612 }', '{ "City of Dalaran", 1416, 0.085, 0.592 }')
        if text != TEXT[f]:
            open(os.path.join(HERE, "Data", f), "w", encoding="utf-8").write(text)


def tab(e):
    return "{ " + ", ".join(e) + " }"


def main():
    save_quests()
    STEP5.update(research_step5.build(mark, sides, write))
    q = ["local _, ns = ...\n\n-- What somebody who has done it would tell you: g = where you pick it up, d = while you do it, h = where you hand it in, a = all along.\nns.QuestNotes = {"]
    order = {"a": 0, "g": 1, "d": 2, "h": 3}
    for i in sorted(NOTES):
        ts = [t for _, t in sorted(((order[w], n), w + t.replace("|", "/")) for n, (w, t) in enumerate(NOTES[i]))]
        q.append("[%d]=%s," % (i, lua("|".join(ts))))
    q.append("}\n\n-- What it means for the plan: skip = not worth it, less = only when you pass by, solo = alone from this level, group = this many players, minutes = at least\nns.QuestPlan = {")
    for i in sorted(PLAN):
        q.append("[%d]=%s," % (i, tab(["%s = %s" % (k, "true" if v is True else v) for k, v in sorted(PLAN[i].items())])))
    q.append("}\n\n-- Who can take it: max = highest level, no = not when you know this spell, spell = only when you do\nns.QuestLimits = {")
    for i in sorted(LIMITS):
        q.append("[%d]=%s," % (i, tab(["%s = %d" % kv for kv in sorted(LIMITS[i].items())])))
    q.append("}\n\n-- Quests nobody out here gives: what starts them. { item, who has it, their numbers, inside this dungeon (ns.Doors), or the thickest spot }\nns.QuestStarts = {")
    for i in sorted(STARTS):
        e = STARTS[i]
        if not sides(i) or not (e["who"] or e.get("item") or e.get("door") or e.get("how")):
            continue
        b = []
        if e.get("how"):
            b.append("how = " + lua(e["how"]))
        if e.get("item"):
            b.append("item = " + lua(e["item"]))
        if e["who"]:
            b.append("who = " + tab([lua(w) for w in e["who"][:3]]))
        if e["npc"]:
            b.append("npc = " + tab([str(n) for n in e["npc"][:6]]))
        if e.get("door"):
            b.append("door = %d" % e["door"])
        elif e.get("m"):
            b.append("m = %d, x = %s, y = %s" % (e["m"], num(e["x"] / 100), num(e["y"] / 100)))
        q.append("[%d]=%s," % (i, tab(b)))
    q.append("}\n")
    write("QuestNotes.lua", "\n".join(q))

    by = collections.defaultdict(list)
    for e in PERILS.values():
        for m, x, y, s in e["spots"]:
            by[m].append(tab([num(x / 100), num(y / 100), num(s / 100), str(e["lv"]), str(e["kind"]), lua(e["side"]) if e["side"] else "false", lua(e["name"]), str(e["npc"])]))
    p = ["local _, ns = ...\n\n-- Who to keep away from, by map: { x, y, how far it roams (share of the map), level, 0 normal | 1 elite | 2 rare elite | 3 boss, whose side it's on or false, name, creature number }\nns.Perils = {"]
    for m in sorted(by):
        p.append("[%d] = {\n\t%s,\n}," % (m, ",\n\t".join(sorted(by[m]))))
    p.append("}\n\n-- Guards that attack the other side: { map, x, y, yards to the last of them, level, side, name }\nns.GuardPosts = {")
    for g in sorted(GUARDS):
        p.append("\t" + tab([str(g[0]), num(g[1] / 100), num(g[2] / 100), str(g[3]), str(g[4]), lua(g[5]), lua(g[6])]) + ",")
    p.append("}\n")
    write("Perils.lua", "\n".join(p))

    p = ["local _, ns = ...\n"]
    for k, says in (("Mailboxes", "map, x, y"), ("Stables", "map, x, y, who, side"), ("SpiritHealers", "map, x, y")):
        p.append("-- { %s }\nns.%s = {" % (says, k))
        for e in sorted(PLACES[k]):
            p.append("\t" + tab([str(e[0]), num(e[1]), num(e[2])] + [lua(x) for x in e[3:]]) + ",")
        p.append("}\n")
    write("Places.lua", "\n".join(p))

    p = ["local _, ns = ...\n\nfor id, r in pairs({ " + ", ".join("[%d] = { %d, %d }" % (m, *LEVELS[m]) for m in sorted(LEVELS)) + " }) do ns.ZoneLevels[id] = r end\n\n-- What's worth knowing about a zone: { way | care | rare | tip, side or \"\", text }\nns.ZoneNotes = {"]
    for m in sorted(ZN):
        p.append("[%d] = {\n\t%s,\n}," % (m, ",\n\t".join(tab([lua(k), lua(sd), lua(t)]) for k, sd, t in ZN[m])))
    p.append("}\n")
    write("ZoneNotes.lua", "\n".join(p))

    p = ["local _, ns = ...\n\nns.DungeonFacts = {"]
    for n in sorted(DF):
        d, b = DF[n], []
        for k in ("minutes",):
            if d.get(k):
                b.append("%s = %d" % (k, d[k]))
        for k in ("long", "way", "bosses", "needs", "care", "worth", "mount", "respawn", "doorsay"):
            if d.get(k):
                b.append("%s = %s" % (k, lua(d[k])))
        if d.get("door"):
            b.append("door = { %d, %s, %s }" % (d["door"][0], num(d["door"][1]), num(d["door"][2])))
        if d.get("doors"):
            b.append("doors = { " + ", ".join("{ %d, %s, %s, %s }" % (m, num(x), num(y), lua(t)) for m, x, y, t in d["doors"]) + " }")
        if b:
            p.append("\t[%s] = {\n\t\t%s,\n\t}," % (lua(n), ",\n\t\t".join(b)))
    p.append("}\n\n-- Gear worth going for: { item, name, whose, what, for which classes }\nns.DungeonLoot = {")
    for n in sorted(LOOT):
        p.append("\t[%s] = {\n\t\t%s,\n\t}," % (lua(n), ",\n\t\t".join(tab([str(i), lua(a), lua(bo), lua(w), lua(c)]) for i, a, bo, w, c in LOOT[n])))
    p.append("}\n")
    write("DungeonFacts.lua", "\n".join(p))

    p = ["local _, ns = ...\n\n-- Profession trainers Data/ProfTrainers.lua doesn't have: the Horde's, and those on Forever's new maps. { profession, name, place, map, x, y, side, ranks they teach }\nns.ProfTrainersMore = {"]
    for t in sorted(TRAIN):
        p.append("\t" + tab([lua(t[0]), lua(t[1]), lua(t[2]), str(t[3]), num(t[4]), num(t[5]), lua(t[6]), lua(t[7])]) + ",")
    p.append("}\n")
    write("ProfTrainersMore.lua", "\n".join(p))

    p = ["local _, ns = ...\n\n-- Where a class quest line starts: [the spell it ends with] = { { quest, its name, who, map, x, y }, ... }\nns.ClassQuestStarts = {"]
    for i in sorted(CHAIN):
        p.append("[%d] = { %s }," % (i, ", ".join(tab([str(a), lua(b), lua(c), str(m), num(x), num(y)]) for a, b, c, m, x, y in CHAIN[i])))
    p.append("}\n\n-- Portal and demon trainers: { kind, map, x, y, name, side }\nfor _, t in ipairs({")
    for k, m, x, y, n, sd in KINDS:
        p.append("\t" + tab([lua(k), str(m), num(x), num(y), lua(n), lua(sd)]) + ",")
    p.append("}) do ns.Trainers[#ns.Trainers + 1] = t end\n\n-- Where these stand now: { name, map, x, y, a second spot }\nfor _, m in ipairs({")
    for n, m, x, y, second in MOVED:
        p.append("\t" + tab([lua(n), str(m), num(x), num(y), "true" if second else "false"]) + ",")
    p.append("}) do\n\tlocal more = {}\n\tfor _, t in ipairs(ns.Trainers) do\n\t\tif t[5] == m[1] then\n\t\t\tif m[5] then more[1] = { t[1], m[2], m[3], m[4], t[5], t[6] } elseif t[2] == m[2] then t[3], t[4] = m[3], m[4] end\n\t\tend\n\tend\n\tif more[1] then ns.Trainers[#ns.Trainers + 1] = more[1] end\nend\n")
    p.append("-- The mage's library: hand in one of these for the Study spell (Research Access). { book, side, where }\nns.MageBooks = {")
    for n, sd, w in BOOKS:
        p.append("\t" + tab([lua(n), lua(sd), lua(w)]) + ",")
    p.append("}\n\n-- Beasts that teach your pet: { ability, rank, pet level, beast, lowest, highest level, map, x, y, note }\nns.PetTeachers = {")
    for e in sorted(set(TEACH)):
        p.append("\t" + tab([lua(e[0]), str(e[1]), str(e[2]), lua(e[3]), str(e[4]), str(e[5]), str(e[6]), num(e[7]), num(e[8]), lua(e[9]) if e[9] else "nil"]) + ",")
    p.append("}\n\n-- More pets worth taming, as in Data/PetFinds.lua: { name, family, lowest, highest level, map, look, why, x, y, creature number }\nns.PetFindsMore = {")
    for e in PETS:
        p.append("\t" + tab([lua(e[0]), lua(e[1]), str(e[2]), str(e[3]), str(e[4]), lua(e[5]) if e[5] else "false", lua(e[6]), num(e[7]), num(e[8]), str(e[9])]) + ",")
    p.append("}\n\n-- Leveling plans for the specs Data/Talents.lua doesn't have, every step checked against the game's own tree\nns.TalentPlansMore = {")
    for c, n, src, order in PLANS:
        p.append("\t{ %s, %s, %s, { %s } }," % (lua(c), lua(n), lua(src), ", ".join("{ %s, %d }" % (lua(a), b) for a, b in order)))
    p.append("}\n")
    write("ClassFacts.lua", "\n".join(p))

    # what an earlier run put into the quest lines is still built in, though this one finds it there
    path = os.path.join(HERE, "research", "ledger.tsv")
    if os.path.exists(path):
        for line in open(path, encoding="utf-8"):
            p_ = line.rstrip("\n").split("\t")
            if len(p_) == 4 and p_[2] == "used" and p_[3].startswith("quest line") and LEDGER.get((p_[0], int(p_[1])), ("",))[0] == "right":
                LEDGER[(p_[0], int(p_[1]))] = ("used", p_[3])
    # the ledger and the count
    total = collections.OrderedDict()
    lines, missing = ["file\tline\tstate\twhere or why"], []
    for f in files():
        c = total.setdefault(f, collections.Counter())
        for r in rows(f):
            st = LEDGER.get((f, r["line"]))
            if not st or st[0] == "?":
                missing.append((f, r["line"], r["kind"], r["id"], r["name"], r["field"], r["value"][:80]))
                continue
            c[st[0]] += 1
            lines.append("%s\t%d\t%s\t%s" % (f, r["line"], st[0], st[1]))
    if missing:
        for m in missing[:40]:
            print("UNDECIDED", m)
        raise SystemExit("%d rows nobody decided on" % len(missing))
    open(os.path.join(HERE, "research", "ledger.tsv"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
    why = collections.Counter()
    for (f, _), (st, w) in LEDGER.items():
        if st == "out":
            why[w] += 1
    where = collections.Counter(re.split(r"[:(]", w)[0].strip() for st, w in LEDGER.values() if st == "used")
    s = sum(total.values(), collections.Counter())
    n = sum(s.values())
    md = ["# What of the research is in the addon (v0.68.0)\n", "Made by tools/research.py, which decides on every row and stops when one is left. Row by row: research/ledger.tsv.\n",
          "| | Rows |\n|---|---|", "| Built in | %s |" % f"{s['used']:,}", "| Already right (checked against the addon's data) | %s |" % f"{s['right']:,}", "| Left out, with a reason | %s |" % f"{s['out']:,}",
          "| **All rows** | **%s** |\n" % f"{n:,}",
          "## File by file\n\n| File | Rows | Built in | Already right | Left out |\n|---|---|---|---|---|"]
    for f, c in total.items():
        md.append("| %s | %d | %s | %s | %s |" % (f, sum(c.values()), c["used"] or "", c["right"] or "", c["out"] or ""))
    md.append("\n## Why rows were left out\n\n| Reason | Rows |\n|---|---|")
    md += ["| %s | %d |" % (w[0].upper() + w[1:], k) for w, k in why.most_common()]
    md.append("\n## Where the rows went\n\n| Place | Rows |\n|---|---|")
    md += ["| %s | %d |" % (w, k) for w, k in where.most_common()]
    open(os.path.join(HERE, "research", "BUILT-IN.md"), "w", encoding="utf-8").write("\n".join(md) + "\n")
    assert sum(s.values()) == s["used"] + s["right"] + s["out"]
    print("%d rows: %d built in, %d already right, %d left out" % (n, s["used"], s["right"], s["out"]), STEP5)
    print("quest lines changed:", dict(changed), "| notes for", len(NOTES), "quests | starts", len(STARTS), "| perils", len(PERILS), "| guard posts", len(GUARDS), "| trainers", len(TRAIN), "| pet teachers", len(set(TEACH)), "| plans", len(PLANS))


if __name__ == "__main__" and os.environ.get("PEEK"):
    c = collections.Counter((k[0], v[0]) for k, v in LEDGER.items())
    for k, v in sorted(c.items()):
        print(k, v)
    left = collections.Counter()
    for f in files():
        for r in rows(f):
            if (f, r["line"]) not in LEDGER or LEDGER[(f, r["line"])][0] == "?":
                left[(f, r["kind"], r["field"][:40])] += 1
    print("LEFT", len(left)); [print("  ", k, v) for k, v in left.most_common(70)]
    print(changed, len(STARTS), len(NOTES), len(PLAN), len(LIMITS), len(PERILS), len(GUARDS), {k: len(v) for k, v in ZN.items()})
    for i in list(STARTS)[::14]: print(i, NAMES.get(i), STARTS[i])

if __name__ == "__main__" and not os.environ.get("PEEK"):
    main()
