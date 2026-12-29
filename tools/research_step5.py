"""Step 5 of the plan: professions, weapons and gear by class, writs, crates and the camp. Called by tools/research.py.

Writes Data/ProfMore.lua, Data/Favor.lua, Data/GearPlan.lua and Data/Money.lua, and checks Data/Recipes.lua (tools/gen_recipes.py makes that one) for every recipe a shop has.
"""
import collections
import os
import re

from research_lib import HERE, rows
from research_notes import ZONES

SIDE = {"Alliance": "A", "Horde": "H", "both": "AH", "side unknown": "AH"}
CLASS = {"Warrior": "1", "Paladin": "2", "Hunter": "3", "Rogue": "4", "Priest": "5", "Shaman": "7", "Mage": "8", "Warlock": "9", "Druid": "B"}
STAT = {"Str": "Strength", "Agi": "Agility", "Sta": "Stamina", "Int": "Intellect", "Spi": "Spirit"}


def lua(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


def num(v):
    return ("%.4f" % float(v)).rstrip("0").rstrip(".")


def copper(text):
    return sum(int(n) * {"g": 10000, "s": 100, "c": 1}[u] for n, u in re.findall(r"(\d+)\s?([gsc])\b", text))


def sellers(text):
    """[(name, side, map, x, y, limited)] of "A#1 (both) map 1431 Duskwood 1.0, 2.0 limited 1 | ..."; without a spot: map 0."""
    out = []
    for s in text.split(" | "):
        m = re.match(r"(.+?)#\d+ \((Alliance|Horde|both|side unknown)\)(?: map (\d+) [^\d]+ ([\d.]+), ([\d.]+)| no spot)(.*)$", s.strip())
        if m:
            out.append((m[1], SIDE[m[2]], int(m[3] or 0), float(m[4] or 0) / 100, float(m[5] or 0) / 100, "limited" in m[6]))
    return out


def zone(m):
    z = ZONES[m]
    return z[:1].upper() + z[1:] if z.startswith("the ") else z


def build(mark, sides, write):
    book_text = open(os.path.join(HERE, "Data", "Recipes.lua"), encoding="utf-8").read()
    book = {}  # what it's called -> [(profession, skill, recipe item)]
    prof = None
    for line in book_text.split("\n"):
        m = re.match(r'^\t\["?([A-Z][A-Za-z ]+?)"?\] = \{$|^\t([A-Z]\w+) = \{$', line)
        if m:
            prof = m[1] or m[2]
        m = re.match(r'^\t\t\[(\d+)\]="(.*)",$', line)
        if m:
            f = m[2].replace('\\"', '"').split("^")
            book.setdefault(f[13], []).append((prof, int(f[0]), int(f[7] or 0)))
    teaches = {e[2]: (n, e[0]) for n, l in book.items() for e in l if e[2]}

    # 1. recipes in shops -----------------------------------------------------------------------------------------
    for r in rows("7-recipe-vendors"):
        if int(r["id"]) in teaches:
            mark(r, "used", "Data/Recipes.lua: who sells it, for \"Level this\"")
        else:
            mark(r, "right", "the book for a profession's next rank: Core/Professions.lua has its seller")

    # 2. the plans ------------------------------------------------------------------------------------------------
    old = open(os.path.join(HERE, "Data", "ProfGuide.lua"), encoding="utf-8").read()
    ids = dict((a, int(b)) for a, b in re.findall(r'\["([^"]+)"\] = (\d+)', open(os.path.join(HERE, "Data", "ItemIDs.lua"), encoding="utf-8").read()))
    ids_more = {}
    plans, alts = collections.OrderedDict(), collections.OrderedDict()
    whole = ("Alchemy", "Blacksmithing", "Engineering")
    for r in rows("7-profession-routes"):
        m = re.match(r"(.+) (\d+)-(\d+)$", r["field"])
        p, a, b = m[1], int(m[2]), int(m[3])
        mats = [(x[1], int(x[2])) for x in (re.match(r"(.+) (\d+)$", s) for s in re.match(r"one craft: (.*?);", r["value"])[1].split(", "))]
        v = r["value"]
        src, horde, recipe = "trainer", None, None
        if "known from the start" in v:
            src = "known"
        elif "sold by:" in v:
            at = [s for s in sellers(v.split("sold by: ")[1])]
            said = {}
            for side in "AH":
                l = [s for s in at if side in s[1] and s[2]]
                if l:
                    said[side] = "%s in %s%s%s" % (l[0][0], ZONES[l[0][2]], "" if l[0][2] in (1453, 1454, 1455, 1456, 1457, 1458) else " (%.1f, %.1f)" % (l[0][3] * 100, l[0][4] * 100), ", who has one at a time" if l[0][5] else "")
            src, horde = said.get("A") or "?", said.get("H") or "?"
            if horde == src:
                horde = None
            e = [x for x in book.get(r["name"], []) if x[0] == p and x[2]]
            if e:
                price = copper((re.search(r"price about ([\dgsc ]+)", v) or ["", ""])[1])
                recipe = (e[0][2], price or 10000, {"Blacksmithing": "Plans", "Engineering": "Schematic", "Tailoring": "Pattern", "Leatherworking": "Pattern", "Enchanting": "Formula"}.get(p, "Recipe") + ": " + r["name"], len([s for s in at if s[2]]) < 5)
        elif "recipe not in the data" in v:
            src = "?"
        step = dict(a=a, b=b, name=r["name"], mats=mats, src=src, horde=horde, recipe=recipe)
        have = re.search(r'\{ (\d+), (\d+), "%s"' % re.escape(r["name"]), old)
        if p in whole:
            plans.setdefault(p, []).append(step)
            mark(r, "used", "Data/ProfMore.lua: the plan from 1 to 300")
        elif have and int(have[1]) <= a and int(have[2]) >= b:
            if r["name"] in ("Enchant Boots - Stamina", "Enchant Chest - Superior Stamina", "Enchant Cloak - Superior Defense"):
                mark(r, "used", "Data/ProfGuide.lua: the materials, which the plan didn't have")
            else:
                mark(r, "right", "the plan has this step")
        else:
            alts.setdefault(p, []).append(step)
            mark(r, "used", "Data/ProfMore.lua: another way through the same skill")
    for l in list(plans.values()) + list(alts.values()):
        for s in l:
            for n, _ in s["mats"]:
                if n not in ids:
                    ids_more[n] = None
    for p, l in plans.items():  # no holes, nothing twice
        at = 1
        for s in l:
            assert s["a"] == at, (p, s["a"], at)
            at = s["b"]
        assert at == 300, (p, at)

    known = {}
    for part in ("Silverleaf 765, Empty Vial 3371, Peacebloom 2447, Mageroyal 785, Earthroot 2449, Briarthorn 2450, Stranglekelp 3820, Kingsblood 3356, Leaded Vial 3372, Goldthorn 3821, Khadgar's Whisker 3358, Iron Bar 3575, "
                 "Black Vitriol 9262, Purple Lotus 8831, Firebloom 4625, Arthas' Tears 8836, Crystal Vial 8925, Sungrass 8838, Blindweed 8839, Plaguebloom 13466, Murloc Eye 730, Rough Stone 2835, Copper Bar 2840, Silver Bar 2842, "
                 "Rough Grinding Stone 3470, Bronze Bar 2841, Heavy Stone 2838, Strong Flux 3466, Coarse Grinding Stone 3478, Green Dye 2605, Heavy Grinding Stone 3486, Mithril Bar 3860, Steel Bar 3859, Dense Stone 12365, "
                 "Solid Grinding Stone 7966, Arcanite Bar 12360, Dense Grinding Stone 12644, Truesilver Bar 6037, Star Ruby 7910, Thorium Bar 12359, Essence of Air 7082, Azerothium Bar 249726, Large Opal 12799, "
                 "Handful of Copper Bolts 4359, Rough Blasting Powder 4357, Coarse Stone 2836, Coarse Blasting Powder 4364, Weak Flux 2880, Bronze Tube 4371, Moss Agate 1206, Bronze Framework 4382, Whirring Bronze Gizmo 4375, "
                 "Heavy Blasting Powder 4377, Solid Stone 7912, Solid Blasting Powder 10505, Mithril Casing 10561, Unstable Trigger 10560, Ironweb Spider Silk 14227, Essence of Earth 7076, Living Essence 12803, "
                 "Small Brilliant Shard 14343, Large Brilliant Shard 14344, Dream Dust 11176, Illusion Dust 16204, Greater Eternal Essence 16203, Arcanite Rod 16206, Golden Pearl 13926, Lesser Astral Essence 10998, "
                 "Raw Brilliant Smallfish 6291, Raw Longjaw Mud Snapper 6289, Raw Bristle Whisker Catfish 6308, Raw Spotted Yellowtail 4603, Large Raw Mightfish 13893, Strange Dust 10940, Soul Dust 11083, Vision Dust 11137, "
                 "Greater Magic Essence 10939, Lesser Mystic Essence 11134, Coal 3857, Copper Ore 2770, Tin Ore 2771, Tin Bar 3576, Gold Bar 3577, "
                 "Silver Ore 2775, Iron Ore 2772, Gold Ore 2776, Mithril Ore 3858, Truesilver Ore 7911, Thorium Ore 10620, Dark Iron Ore 11370, Dark Iron Bar 11371, Bruiseweed 2453, Wild Steelbloom 3355, Grave Moss 3369, "
                 "Liferoot 3357, Fadeleaf 3818, Wintersbite 3819, Golden Sansam 13464, Ghost Mushroom 8845, Gromsblood 8846, Dreamfoil 13463, Mountain Silversage 13465, Icecap 13467, Small Glimmering Shard 10978, "
                 "Large Glimmering Shard 11084, Greater Astral Essence 11082, Small Glowing Shard 11138, Large Glowing Shard 11139, Greater Mystic Essence 11135, Small Radiant Shard 11177, Large Radiant Shard 11178, "
                 "Greater Nether Essence 11175, Cured Thick Hide 8172, Copper Tube 4361, Copper Modulator 4363, Gold Power Core 10558, Iron Strut 4387, Mithril Tube 10559, Thorium Widget 15994, "
                 "Truesilver Transformer 18631, Thorium Tube 16000, Mote of Magic 247786").split(", "):
        m = re.match(r"(.+) (\d+)$", part)
        known[m[1]] = int(m[2])
    for n in ids_more:
        assert n in known, n
    for n, i in known.items():
        if n not in ids:
            ids_more[n] = i

    def step_lua(s):
        b = [str(s["a"]), str(s["b"]), lua(s["name"]), "{ " + ", ".join("{ %s, %d }" % (lua(n), c) for n, c in s["mats"]) + " }", lua(s["src"])]
        if s["horde"]:
            b.append("horde = " + lua(s["horde"]))
        if s["recipe"]:
            b.append("recipe = { %d, %d, %s%s }" % (s["recipe"][0], s["recipe"][1], lua(s["recipe"][2]), ", vendor = true" if s["recipe"][3] else ""))
        return "\t\t{ " + ", ".join(b) + " },"

    zones, nodes, waters = collections.OrderedDict(), [], []
    names = {re.sub(r"[^a-z]", "", v.replace("the ", "").lower()): k for k, v in ZONES.items()}

    def zone_ids(text):
        out = []
        for part in re.split(r", | and ", text):
            k = re.sub(r"[^a-z]", "", part.lower())
            hit = [i for n, i in names.items() if k and (n.startswith(k) or k.startswith(n) and len(n) > 4)]
            if hit:
                out.append(hit[0])
        return out
    for r in rows("7-gathering"):
        n, f, v = r["name"], r["field"], r["value"]
        if n.startswith("Mining: "):
            m = re.match(r"(\d+)(?:, grey at (\d+))?", v)
            nodes.append((n[8:], int(m[1])))
            mark(r, "used", "Data/ProfMore.lua: the skill each vein asks for")
        elif n.startswith("Smelting"):
            mark(r, "used", "Data/ProfMore.lua: what a miner smelts")
        elif n == "Fishing":
            m = re.match(r"(\d+)(?: to cast,)? (?:and )?(\d+)", v)
            waters.append((int(m[1]), int(m[2]), zone_ids(f), f))
            mark(r, "used", "Data/ProfMore.lua: where to fish at your skill")
        elif re.match(r"\d+-\d+$", f):
            a, b = f.split("-")
            zones.setdefault(n, []).append((int(a), int(b), v[:1].upper() + v[1:]))
            mark(r, "used", "Data/ProfMore.lua: the zones for each stretch of skill")
        else:
            mark(r, "used", "Data/ProfMore.lua: herbs come two at a time since Dec 17")
    p_ = ["local _, ns = ...\n", "-- Item numbers for the materials below (Core/ProfGuide.lua drops one whose name is different in the game).\nfor name, id in pairs({"]
    p_ += ["\t[%s] = %d," % (lua(n), i) for n, i in sorted(ids_more.items())]
    p_.append("}) do ns.ItemIDs[name] = ns.ItemIDs[name] or id end\n")
    p_.append("-- The plans Data/ProfGuide.lua didn't have, the same fields; horde = where the Horde gets the recipe. (Wowhead's Forever guides, Nov 2026.)\nlocal SOURCE = \"Wowhead Forever planner (Nov 2026)\"")
    for p, l in plans.items():
        p_.append("ns.ProfRoutes.%s = {\n\t\tsource = SOURCE,\n%s\n}" % (p, "\n".join(step_lua(s) for s in l)))
    p_.append("\n-- Other ways through the same skills: the trip and \"Level this\" take whichever costs you least.")
    for p, l in alts.items():
        key = "[%s]" % lua(p) if " " in p else "." + p
        p_.append("ns.ProfAlts%s = ns.ProfAlts%s or {}\nfor _, s in ipairs({\n%s\n}) do table.insert(ns.ProfAlts%s, s) end" % (key, key, "\n".join(step_lua(s) for s in l), key))
    p_.append("\n-- Vials, flux and the like: a trade supplies vendor has them.\nfor _, name in ipairs({ \"Empty Vial\", \"Leaded Vial\", \"Crystal Vial\", \"Weak Flux\", \"Strong Flux\", \"Green Dye\", \"Coal\" }) do ns.ProfVendorMats[name] = true end")
    p_.append("\n-- Where a gathering skill goes up, in words: { from, to, where }")
    p_.append("ns.GatherZones = {\n%s\n}" % "\n".join("\t%s = { %s }," % (n, ", ".join("{ %d, %d, %s }" % (a, b, lua(t)) for a, b, t in l)) for n, l in zones.items()))
    p_.append("\n-- The Mining each vein asks for: { vein, skill }\nns.Veins = { %s }" % ", ".join("{ %s, %d }" % (lua(a), b) for a, b in nodes))
    p_.append("\n-- Fishing: { skill to cast there, skill at which nothing gets away, { maps } }\nns.Waters = {\n%s\n}" % "\n".join("\t{ %d, %d, { %s } }, -- %s" % (a, b, ", ".join(map(str, l)), t) for a, b, l, t in waters))
    write("ProfMore.lua", "\n".join(p_) + "\n")

    # 3. writs, crates, the camp ----------------------------------------------------------------------------------
    RANK = {10: 1, 20: 2, 35: 3}
    byname = {re.sub(r"[^a-z]", "", n.lower()): l for n, l in book.items()}
    writs, last = [], "Alchemy"
    for r in rows("7-writs"):
        item = r["name"].replace("Craftsman's Writ: ", "")
        m = re.match(r"needs level (\d+); (.+?)#(\d+) \([^)]*\) map (\d+) [^\d]+ ([\d.]+), ([\d.]+)$", r["value"])
        hit = byname.get(re.sub(r"[^a-z]", "", item.lower())) or byname.get(re.sub(r"[^a-z]", "", item.lower().replace("adjuster", "adjustor")))
        hit = [h for h in hit or [] if h[0] != "Cooking"]
        if hit:
            last = hit[0][0]
        writs.append((int(r["id"]), item, last, hit[0][1] if hit else 0, RANK[int(m[1])], m[2], int(m[4]), float(m[5]) / 100, float(m[6]) / 100))
        mark(r, "used", "Data/Favor.lua: what it wants and who takes it")
    has = {w[0] for w in writs}
    for r in rows("3-gaps"):
        if "Craftsman's Writ" in r["name"]:
            mark(r, "used" if int(r["id"]) in has else "out", "Data/Favor.lua: writs start from the paper itself, found or bought" if int(r["id"]) in has else "no customer known for this one")
        elif "Sealed" in r["value"] and "Writ" in r["value"]:
            mark(r, "used", "Data/Favor.lua: writs start from the paper itself, found or bought")
    for r in rows("9-checks"):
        if r["kind"] == "writ":
            mark(r, "used", "Data/Favor.lua: each writ pays once")
    for r in rows("3-writs"):
        if r["id"] == "94316":
            mark(r, "right", "its customer still takes it, and that's all the data says")
        elif r["name"] == "A Sealed Crate" or r["id"] == "95816" or r["id"] == "94212":
            mark(r, "right", "nothing for leveling: the planner doesn't offer it" if r["id"] == "95816" else "each writ has its own customer in our data" if r["id"] == "94212" else "no XP: the crates are on the \"Level this\" page")
        else:
            mark(r, "used", "Data/Favor.lua: what writs and the camp's quests pay")
    crates, camp, favor = [], [], []
    KIND = {"Curiosities": "Enchanting", "Fabrics": "Tailoring,Leatherworking", "Herbs": "Herbalism", "Ingots": "Mining", "Ore": "Mining", "Parts": "Engineering", "Textiles": "Skinning,Tailoring"}
    sell = {"A": [], "H": []}
    for r in rows("7-favor-camp"):
        v = r["value"]
        if r["kind"] == "crate":
            m = re.match(r"(.+); (\d+) Merchant's Favor; level (\d+)$", v)
            wants = [re.match(r"(.+) (\d+)$", w) for w in m[1].split(" or ")]
            crates.append((int(r["id"]), r["name"].replace("Waylaid Crate: ", ""), int(m[3]), int(m[2]), KIND[r["name"].split()[-1]], [(w[1], int(w[2])) for w in wants]))
            mark(r, "used", "Data/Favor.lua: what each crate takes")
        elif r["kind"] == "camp":
            m = re.match(r"([A-Z][A-Za-z ]+?) (\d+)$", r["field"])
            if "MISSING" in v:
                mark(r, "used", "Data/ProfGuide.lua: camp objects")
            elif m:
                camp.append((m[1], r["name"], int(m[2]), re.sub(r"recipe drops from (.+?) \(dungeon bosses\).*", r"\1", v)))
                mark(r, "used", "Data/Favor.lua: the bigger camp objects")
            else:
                mark(r, "used", "UI/PageLevel.lua: how many objects a campfire holds")
        elif "recipe sellers of the" in r["name"]:
            side = "A" if "Alliance" in r["name"] else "H"
            for s in v.split("; "):
                m = re.match(r"(.+?) (Alchemist|Blacksmith|Chef|Enchanter|Engineer|Leatherworker|Tailor) map (\d+) [^\d]+ ([\d.]+), ([\d.]+)", s)
                sell[side].append(({"Alchemist": "Alchemy", "Blacksmith": "Blacksmithing", "Chef": "Cooking", "Enchanter": "Enchanting", "Engineer": "Engineering", "Leatherworker": "Leatherworking", "Tailor": "Tailoring"}[m[2]], m[1], int(m[3]), float(m[4]) / 100, float(m[5]) / 100))
            mark(r, "used", "Data/Favor.lua: who sells recipes for Favor")
        else:
            mark(r, "used", "Data/Favor.lua: what writs and the camp's quests pay")
    f_ = ["local _, ns = ...\n",
          "-- Craftsman's Writs: found on creatures from level 10 up, in chests and dungeons, or bought at the auction house. Each pays once a character (since Dec 8). { quest, what it wants, craft, skill for it (0: not known), 1 Journeyman | 2 Expert | 3 Artisan, who takes it, map, x, y }",
          "ns.Writs = {"]
    f_ += ["\t{ %d, %s, %s, %d, %d, %s, %d, %s, %s }," % (q, lua(i), lua(p), sk, k, lua(w), m, num(x), num(y)) for q, i, p, sk, k, w, m, x, y in writs]
    f_.append("}\n-- By rank: { character level, reputation, the most it pays in copper }\nns.WritRanks = { { 10, 175, 10000 }, { 20, 225, 25000 }, { 35, 300, 60000 } }\n")
    f_.append("-- Waylaid Crates: one of these fills it. { item, name, level, Merchant's Favor, crafts and gatherers it suits, { { what, how many } } }\nns.Crates = {")
    f_ += ["\t{ %d, %s, %d, %d, %s, { %s } }," % (i, lua(n), l, fv, lua(k), ", ".join("{ %s, %d }" % (lua(a), b) for a, b in w)) for i, n, l, fv, k, w in crates]
    f_.append("}\n\n-- Who takes crates and sells recipes for Favor, by side: camp = { map, x, y, who takes the crates, where }, [craft] = { who, map, x, y }\nns.FavorCamp = {")
    for s, at in (("A", '{ 1433, 0.097, 0.709, "Marcy Baker", "Three Corners, Redridge" }'), ("H", '{ 1413, 0.501, 0.294, "Dokimi", "west of the Crossroads, the Barrens" }')):
        f_.append("\t%s = { camp = %s, %s }," % (s, at, ", ".join("%s = { %s, %d, %s, %s }" % (p, lua(w), m, num(x), num(y)) for p, w, m, x, y in sell[s])))
    f_.append("}\n-- The three quests that pay for it: { Alliance, Horde, name, what it wants, what it pays }\nns.FavorQuests = {")
    f_.append('\t{ 98247, 98248, "Shipping Label", "your first crate or writ starts it", "660 XP, 50 Favor, 2,000 reputation" },\n\t{ 100360, 100361, "You\'re Hired!", "three more filled crates, any rank", "25 Favor, a Journeyman writ, 3,000 reputation" },\n\t{ 100362, 100363, "Special Deliveries", "three writs", "30 Favor, a writ of your choice, 4,000 reputation" },\n}\n')
    f_.append("-- The bigger camp objects, whose recipes drop from dungeon bosses and can be traded: { profession, object, skill, who drops it }\nns.CampMore = {")
    f_ += ["\t{ %s, %s, %d, %s }," % (lua(p), lua(n), s, lua(w)) for p, n, s, w in camp]
    f_.append("}\n")
    write("Favor.lua", "\n".join(f_))

    # 4. gear -----------------------------------------------------------------------------------------------------
    gear, plan, plans_by = collections.OrderedDict(), {}, {}
    for r in rows("7-quest-rewards"):
        q, l = int(r["id"]), []
        for m in re.finditer(r"(?:^|: |\| )([^|#]+?)#(\d+) ([^|]*)", r["value"]):
            l.append("%s%s" % (m[2], "c" if "(choice)" in m[3] else ""))
        assert l, r
        gear[q] = ",".join(l)
        mark(r, "used", "Data/GearPlan.lua: what a quest pays, asked for before you take it")
    for r in rows("7-gear-quests-by-class"):
        c, side, band = r["field"].split(" ")
        m = re.match(r"([\w -]+), from about level (\d+): (.*); quest (\d+) (.+?)(?: \(starts in (.+?)\))?((?: \[\w+\])*)$", r["value"])
        e = plans_by.setdefault((int(m[4]), int(r["id"])), dict(lv=int(m[2]), slot=m[1], stats=m[3], name=r["name"], A="", H="", flags="".join(x[0] for x in re.findall(r"\[(\w+)\]", m[7] or ""))))
        e["lv"] = min(e["lv"], int(m[2]))
        if CLASS[c] not in e[side[0]]:
            e[side[0]] += CLASS[c]
        mark(r, "used", "Data/GearPlan.lua: which quests are worth it for your class")
    for (q, i), e in plans_by.items():
        plan.setdefault(q, []).append("%d^%d^%s^%s^%s^%s^%s^%s" % (i, e["lv"], e["slot"], e["flags"], "".join(sorted(e["A"])), "".join(sorted(e["H"])), e["stats"], e["name"]))
    shop_at, shop_no, shop_rows = [], {}, []
    for r in rows("7-shop-gear"):
        m = re.match(r"level (\d+) (.+)$", r["field"])
        v = r["value"]
        at = sellers(v.split("sellers: ")[-1].split("seller: ")[-1].split("sold by: ")[-1])
        at = [s for s in at if s[2]]
        if not at:
            mark(r, "out", "nobody has written down who sells it")
            continue
        n = []
        for s in at:
            if s[:5] not in shop_no:
                shop_at.append(s[:5])
                shop_no[s[:5]] = len(shop_at)
            n.append(str(shop_no[s[:5]]))
        price = copper((re.search(r"price ([\dgsc ]+)", v) or ["", ""])[1])
        shop_rows.append((int(r["id"]), int(m[1]) if m else 0, price, 1 if any(s[5] for s in at) else 0, ",".join(n), r["name"]))
        mark(r, "used", "Data/GearPlan.lua: gear in ordinary shops")
    weapons = []
    for r in rows("7-weapons"):
        m = re.match(r"(.+?), from level (\d+)$", r["field"])
        kind, _, who = m[1].partition(": ")
        cl = "".join(CLASS[c] for c in CLASS if c in who) or ("12347B" if "two-hander" in kind or "one-hander" in kind else "3" if r["name"] in ("Sturdy Recurve", "Dense Shortbow", "Massive Longbow", "Sylvan Shortbow") else "34" if "thrown" in kind else "589" if "casters" in who else "127" if r["name"] in ("Big Stick", "War Maul", "Zweihander") else "")
        if "casters" in who:
            cl = "589B"
        v = r["value"]
        d = re.match(r"([\d.]+) dps(?:, |; |$)?(.*)$", v)
        rest = (d[2] if d else v).strip()
        side = "A" if "(Alliance)" in v and "(Horde)" not in v or "Alliance" in who else "H" if "(Horde)" in v and "(Alliance)" not in v or "Undead" in who else ""
        quests_ = [int(x) for x in re.findall(r"\b(?:quest |quest)(\d+)\b|\bnumber (\d+)|(?<=Weapons )(\d{5})", rest) for x in x if x]
        craft = re.search(r"Enchanting (\d+)", rest)
        why = "craft" if craft else "shop" if re.search(r"\bshop\b|weapon seller", v) else "rep" if "quartermaster" in v else "quest"
        weapons.append((int(r["id"]), r["name"], cl, int(m[2]), side, float(d[1]) if d else 0, why, int(craft[1]) if craft else 0, quests_[0] if quests_ else 0, tidy_weapon(rest)))
        mark(r, "used", "Data/GearPlan.lua: the next weapon by class")
    rep = []
    for r in rows("7-reputation-vendors"):
        m = re.match(r"(Alliance|Horde|both|side unknown); map (\d+) [^\d]+ ([\d.]+), ([\d.]+); sells: (.+)$", r["value"])
        wares = [(w[2], int(w[4] or 0)) for w in (re.match(r"(.+?)#((\d+)) \((?:.*?, )?level (\d+)\)", x) for x in m[5].split(" | ")) if w]
        rep.append((r["name"], r["field"], SIDE[m[1]], int(m[2]), float(m[3]) / 100, float(m[4]) / 100, wares))
        mark(r, "used", "Data/GearPlan.lua: quartermasters and what they have")
    g_ = ["local _, ns = ...\n", "-- What quests pay in gear: [quest] = \"item, item with a c: one of these to choose\"\nns.QuestGear = {"]
    g_ += ['[%d]="%s",' % (q, t) for q, t in sorted(gear.items())]
    g_.append("}\n\n-- The ones worth it, by class: [quest] = \"item^from about level^slot^d dungeon, e elite^classes of the Alliance^of the Horde^numbers^name\" (more than one: ;). Classes by the game's numbers, B = 11.\nns.GearPlan = {")
    g_ += ["[%d]=%s," % (q, lua(";".join(l))) for q, l in sorted(plan.items())]
    g_.append("}\n\n-- Gear in ordinary shops: { item, level, price in copper, one at a time, sellers, name }\nns.GearShops = {")
    g_ += ["\t{ %d, %s, %s, %s, %s }," % (m, num(x), num(y), lua(w), lua(s)) for w, s, m, x, y in shop_at]
    g_.append("}\nns.ShopGear = {")
    g_ += ["\t{ %d, %d, %d, %s, %s, %s }," % (i, l, p, "true" if o else "false", lua(n), lua(t)) for i, l, p, o, n, t in shop_rows]
    g_.append("}\n\n-- Weapons people level with: { item, name, classes, level, side or \"\", damage a second (0: not known), craft | shop | rep | quest, Enchanting for it, quest, how }\nns.PlanWeapons = {")
    g_ += ["\t{ %d, %s, %s, %d, %s, %s, %s, %d, %d, %s }," % (i, lua(n), lua(c), l, lua(s), num(d), lua(w), k, q, lua(t)) for i, n, c, l, s, d, w, k, q, t in weapons]
    g_.append("}\n\n-- Quartermasters: { who, what, side, map, x, y, { { item, level } } }\nns.RepShops = {")
    g_ += ["\t{ %s, %s, %s, %d, %s, %s, { %s } }," % (lua(w), lua(t), lua(s), m, num(x), num(y), ", ".join("{ %s, %d }" % e for e in l)) for w, t, s, m, x, y, l in rep]
    g_.append("}\n")
    write("GearPlan.lua", "\n".join(g_))

    # 5. money ----------------------------------------------------------------------------------------------------
    mounts, spells, coins, prices, spots = [], {}, {}, [], []
    gold = open(os.path.join(HERE, "Data", "GoldSpots.lua"), encoding="utf-8").read()
    RACE = {"Human": "Human", "Dwarf": "Dwarf", "Gnome": "Gnome", "Night Elf": "NightElf", "Orc": "Orc", "Troll": "Troll", "Tauren": "Tauren", "Undead": "Scourge"}
    for r in rows("7-money-mounts"):
        k, n, f, v = r["kind"], r["name"], r["field"], r["value"]
        if k == "mount seller":
            m = re.search(r"map (\d+) [^\d]+ ([\d.]+), ([\d.]+)", v)
            race = next(c for a, c in RACE.items() if f.startswith(a))
            note = "the only one with the Black Stallion" if "Black Stallion" in f else ""
            if "not checked" in f:
                mark(r, "out", "nobody has checked what he sells")
                continue
            mounts.append((race, n, int(m[1]), float(m[2]) / 100, float(m[3]) / 100, note))
            mark(r, "used", "Data/Money.lua: who sells your people's mounts")
        elif k == "riding":
            if "Skyborne trainer" in f or "gives Apprentice Riding free" in f:
                mark(r, "used", "Data/Town.lua, Data/ClassFacts.lua")
            elif n == "Apprentice Riding":
                mark(r, "used", "UI/PageRoad.lua: another colour costs 20 gold")
            elif n == "Journeyman Riding":
                mark(r, "right", "Core/Road.lua has 1,000 gold, 900 at Honored")
            else:
                mark(r, "used", "UI/PageRoad.lua: another people's mount wants Exalted")
        elif k == "money":
            if f.startswith("all class spells"):
                spells[n.upper()] = [int(x) for x in re.findall(r": (\d+)g", v)]
                mark(r, "used", "Data/Money.lua: what your spells cost by level")
            elif f.startswith("coins an average"):
                coins[n[0]] = [copper(x) for x in re.findall(r": ([\dgsc ]+?) \(", v)]
                mark(r, "used", "Data/Money.lua: what a quest pays in coin")
            elif n == "profession ranks":
                mark(r, "right", "ns.ProfRankCost has these")
            elif n == "auction house":
                mark(r, "right", "Core/Gold.lua takes the house's twentieth off")
            elif n == "quests from level 48":
                mark(r, "right", "the game shows a quest's coin itself")
            else:
                mark(r, "used", "Data/Money.lua: what has to be paid by 40 and by 60")
        elif k == "sells":
            prices.append((n, v))
            mark(r, "used", "Data/Money.lua: what players saw it sell for, when you have no prices of your own")
        elif k == "gold spot":
            m = re.search(r"; (\d+) within one camp around map (\d+) [^\d]+ ([\d.]+), ([\d.]+)", v)
            lv = [int(x) for x in re.findall(r"\d+", f)]
            if '"%s"' % n in gold:
                mark(r, "used" if n == "Thundering Exile" else "right", "Data/GoldSpots.lua" if n == "Thundering Exile" else "the addon has this camp")
            elif int(m[1]) < 8:  # (the page wants at least eight close together)
                mark(r, "out", "too few in one place to clear in circles")
            else:
                spots.append((int(m[2]), float(m[3]), float(m[4]), lv[0], lv[-1], int(m[1]), n, copper(re.search(r"(\d+)(?:-\d+)?s a kill", v)[1] + "s")))
                mark(r, "used", "Data/Money.lua: more camps for gold")
    m_ = ["local _, ns = ...\n", "-- Who sells mounts, by people: { race, who, map, x, y, note }\nns.MountSellers = {"]
    m_ += ["\t{ %s, %s, %d, %s, %s, %s }," % (lua(a), lua(b), c, num(x), num(y), lua(t)) for a, b, c, x, y, t in mounts]
    m_.append("}\n\n-- All class spells learned up to level 20, 30, 40, 50, 60, in gold\nns.SpellCosts = { %s }" % ", ".join("%s = { %s }" % (c, ", ".join(map(str, l))) for c, l in sorted(spells.items())))
    m_.append("-- What an ordinary quest pays in coin, by its level: 1-9, 10-19, ... 50-59, in copper\nns.QuestCoins = { %s }\n" % ", ".join("%s = { %s }" % (c, ", ".join(map(str, l))) for c, l in sorted(coins.items())))
    m_.append("-- What players saw at the auction house in December 2026 (EU and US mixed): only for somebody without prices of their own. { what, prices }\nns.SeenPrices = {")
    m_ += ["\t{ %s, %s }," % (lua(a), lua(b)) for a, b in prices]
    m_.append("}\n\n-- More camps, as in Data/GoldSpots.lua; pay = copper a kill, as somebody counted it who farmed there (what they drop how often, nobody says)\nfor _, s in ipairs({")
    m_ += ["\t{ %d, %s, %s, %d, %d, %d, \"e\", %s, {}, pay = %d }," % (m, num(x), num(y), a, b, c, lua(n), d) for m, x, y, a, b, c, n, d in spots]
    m_.append("}) do ns.GoldSpots[#ns.GoldSpots + 1] = s end\n")
    write("Money.lua", "\n".join(m_))

    for r in rows("7-fixes"):
        n = r["name"]
        if n.startswith("whole professions"):
            mark(r, "used", "Data/ProfMore.lua: the plan from 1 to 300")
        elif n.startswith("gear in shops") or n.startswith("quest rewards ahead"):
            mark(r, "used", "Data/GearPlan.lua, Core/GearPlan.lua")
        elif n.startswith("Craftsman's Writs"):
            mark(r, "used", "Data/Favor.lua: on the \"Level this\" page of the craft")
    return dict(writs=len(writs), crates=len(crates), quest_gear=len(gear), gear_plan=len(plans_by), shop_gear=len(shop_rows), weapons=len(weapons), plans=sum(map(len, plans.values())), alts=sum(map(len, alts.values())))


def tidy_weapon(t):
    t = re.sub(r"\bquest \d+ ", "quest ", t)
    t = re.sub(r"\s*\((?:number|guides)[^)]*\)", "", t)
    t = re.sub(r"\s*\(Data/Town\.lua[^)]*\)", "", t)
    t = re.sub(r"(?:; )?chain The Tempests Weapons.*", "; the chain The Tempest's Weapons", t)
    for a, b in (("Isha Awak (Horde), a level 27 quest", "Isha Awak, at level 27"), (" (Alliance)", ""), (" (Horde)", ""), ("Mages Wand", "Mage's Wand"), ("Rackmores", "Rackmore's"), ("Leonids", "Leonid's"), ("Merchants Favor", "Merchant's Favor"), ("Noggles Lost", "Noggle's Lost"), ("UnGoro", "Un'Goro"),
                 (" 7513 and Nether Force Wand 11263", " and Nether Force Wand"), (", both sides", ""), ("same quest", "quest Stopping the Cycle, Wetlands"), ("same chain", "the chain The Tempest's Weapons"), ("Group quest or 6148", "group quest"), ("group quest or 6148", "group quest"), ("quest 1740, needs dungeons", "needs dungeons"), (", starts with 98223 Old Habits", ", starts with Old Habits"), ("class chain 78261 then The Eye of Bhossca", "class chain, then The Eye of Bhossca")):
        t = t.replace(a, b)
    for a, b in STAT.items():
        t = re.sub(r"(\d+) %s\b" % a, r"\1 " + b, t)
    t = re.sub(r"\s+", " ", t).strip(" ;,.")
    return t[:1].upper() + t[1:]
