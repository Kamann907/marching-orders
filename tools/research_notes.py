"""The advice in research/findings as short sentences for the box: one list a quest, each with when it's worth saying."""
import re
from research_lib import rows, quests

ZONES = {1411: "Durotar", 1412: "Mulgore", 1413: "the Barrens", 1416: "Alterac", 1417: "Arathi", 1418: "the Badlands", 1419: "the Blasted Lands", 1420: "Tirisfal", 1421: "Silverpine",
         1422: "the Western Plaguelands", 1423: "the Eastern Plaguelands", 1424: "Hillsbrad", 1425: "the Hinterlands", 1426: "Dun Morogh", 1427: "Searing Gorge", 1428: "the Burning Steppes", 1429: "Elwynn",
         1431: "Duskwood", 1432: "Loch Modan", 1433: "Redridge", 1434: "Stranglethorn", 1435: "the Swamp of Sorrows", 1436: "Westfall", 1437: "the Wetlands", 1438: "Teldrassil", 1439: "Darkshore",
         1440: "Ashenvale", 1441: "Thousand Needles", 1442: "Stonetalon", 1443: "Desolace", 1444: "Feralas", 1445: "Dustwallow", 1446: "Tanaris", 1447: "Azshara", 1448: "Felwood", 1449: "Un'Goro",
         1450: "Moonglade", 1451: "Silithus", 1452: "Winterspring", 1453: "Stormwind", 1454: "Orgrimmar", 1455: "Ironforge", 1456: "Thunder Bluff", 1457: "Darnassus", 1458: "the Undercity",
         2482: "Hyjal", 2521: "Zephras Isle", 2548: "the Riverglades", 2652: "Shen'dralas"}

# when to say it: g = where you pick it up, d = while you do it, h = where you hand it in, a = all along
WHEN = {"how": "d", "objective": "d", "where": "d", "done where": "d", "drop": "d", "danger": "d", "respawn": "d", "solo": "d", "one player": "d", "group": "a", "help": "a", "skip": "g", "skip alone": "g",
        "not_worth": "g", "needs": "a", "needs_item": "g", "needs before": "g", "before": "g", "order": "a", "with": "g", "together": "g", "goes with": "g", "trip": "g", "handin": "h", "hand in": "h", "giver": "g",
        "giver_at": "g", "count": "d", "minutes": "g", "time": "d", "bug": "d", "killer": "d", "choose one": "g", "runs": "d", "breadcrumb": "g", "trap": "d", "slow": "g", "share": "g", "season": "g",
        "worth it": "g", "party": "d", "leads to": "h", "pays": "g", "not with": "g", "only one of": "g", "chain": "g", "gives": "g", "steps": "d", "repeatable": "h", "side": "g", "hidden": "g", "main chain": "g",
        "xp": None, "xp_note": None, "fixed": None, "data": None, "note": "g", "reward": "g", "reputation": "g", "weekly": "g", "level 60 riding": "g", "first epic mount": "g", "key": "g", "Horde paladin mount": "g",
        "raid quest": "g", "limit": "h", "cost": "g", "whole chain": "g", "time limit": "d", "raid-like": "g", "conflict": None, "missing": None, "giver_item": None}
LEAD = {"needs": "Needs ", "needs_item": "Bring this: ", "needs before": "First: ", "before": "First: ", "respawn": "Comes back: ", "drop": "Drops: ", "minutes": "Minutes: ", "danger": "Careful: ", "killer": "Careful: ",
        "bug": "Stuck? ", "together": "Goes with: ", "goes with": "Goes with ", "cost": "Costs ", "slow": "Slow: ", "worth it": "Worth it: ", "reputation": "Needs ", "handin": "Hand it in to ", "choose one": "One of ",
        "gives": "Gives ", "raid quest": "For raiders: ", "solo": "Alone: ", "one player": "Alone: ", "skip": "Skip it: ", "skip alone": "Not alone: ", "pays": "Pays "}


def lead(field, value):
    """The words in front, unless the sentence says it already."""
    v = value.lower()
    if field in ("needs", "reputation") and re.match(r"(wear|no |starts|has to|in the|outdoor|the |once|quests)", v) and not v.startswith("the virulent") and not v.startswith("the three"):
        return "Needs " if v.startswith("no ") else ""
    if field == "skip" and re.match(r"(skip|.*skip alone)", v):
        return ""
    if field == "group":
        return "In a group: " if re.match(r"(two|three|four|five|full|group|a group|3|15)", v) else ""
    if field == "before" and re.match(r"(nothing|opens)", v):
        return ""
    if field == "worth it" and re.match(r"(once|low|no|only|yes)", v):
        return ""
    if field == "respawn" and v.startswith("more "):
        return ""
    if field == "drop" and re.match(r"(ghostmaw|rare)", v):
        return "Drops: "
    return LEAD.get(field, "")


def names():
    out = {}
    for f in ("QuestsHorde.lua", "Quests.lua"):
        for i, v in quests(f).items():
            out[i] = v[0]
    return out


NAMES = names()
HOME = {}


def home(i):
    """The map a quest is done on: its spots there need no name."""
    if i not in HOME:
        ms = []
        for f in ("Quests.lua", "QuestsHorde.lua"):
            v = CACHE[f].get(i)
            if v:
                ms = [int(m) for m in re.findall(r"(?<!\d)(\d{4}),\d+,\d+", v[9] + "," + v[7] + "," + v[8])]
                break
        HOME[i] = ms[0] if ms else None
    return HOME[i]


CACHE = {f: quests(f) for f in ("Quests.lua", "QuestsHorde.lua")}


def tidy(text, i=None):
    t = text
    at = home(i) if i else None

    def spot(m):
        z = int(m[1])
        if z not in ZONES:
            return m[0]
        z_ = ZONES[z].replace("the ", "")
        said = re.search(r"(?:%s|%s)[ (]*$" % (re.escape(z_), re.escape(z_.split("'")[0])), t[:m.start()])
        return ("" if z == at or said else ZONES[z] + " ") + "%s, %s" % (m[2], m[3])
    t = re.sub(r"\b0\.(\d{3})\s*,\s*0?\.(\d{3})", lambda m: "%.1f, %.1f" % (int(m[1]) / 10, int(m[2]) / 10), t)
    t = re.sub(r"\((0\.\d+),(0\.\d+)\)", lambda m: "(%.1f, %.1f)" % (float(m[1]) * 100, float(m[2]) * 100), t)
    t = re.sub(r"\b(\d{4}) at (\d+(?:\.\d+)?), ?(\d+(?:\.\d+)?)", r"\1,\2,\3", t)
    t = re.sub(r"\b(1[4]\d\d|2482|2521|2548|2652),? ?(\d+(?:\.\d+)?), ?(\d+(?:\.\d+)?)", spot, t)
    t = re.sub(r"\b(1[4]\d\d|2482|2521|2548|2652), (\d+ to \d+), (\d+ to \d+)", lambda m: ("" if int(m[1]) == at else ZONES[int(m[1])] + " ") + m[2] + ", " + m[3], t)
    t = re.sub(r"(\w)#\d+", r"\1", t)

    def quest(m):  # "Rear Guard Patrol (99156)" is enough by its name, a bare number gets it
        n = int(m[1])
        return NAMES[n] if n in NAMES and (n >= 1000 or n in (648, 836, 684, 685, 974, 830, 203, 204, 205)) else m[0]
    t = re.sub(r"([A-Za-z!?.'\"]) \((\d{3,5})(?:, | A\)| H\)|\))", lambda m: m[1] + (" (" if m[0].endswith(", ") else "") if int(m[2]) in NAMES else m[0], t)
    t = re.sub(r"(?<![\d.,(-])\b(\d{3,5})\b(?![\d.]|,\d{3}| XP|%| gold| health| kills| reputation| Barkskin| Timbermaw| places| times| each| in \d|/| of | \w+ (?:Hold|for|more)\b)", quest, t)
    t = re.sub(r"\s*\((?:player comment|quests of this name:[^)]*|two sources[^)]*)\)", "", t)
    t = re.sub(r"\s*\((?:the addon|our data)[^)]*\)", "", t)
    t = re.sub(r"[;,.] *(?:our data|the addon|QuestieDB|the data has|sources? )[^.;]*(?=[.;]|$)", "", t)
    t = re.sub(r"(?i)\bitem \d+ (?=[A-Z])", "", t)
    t = re.sub(r" \((?:item |npc )?\d{4,6}\)", "", t)
    t = t.replace("Written before launch", "").strip(" .;,")
    return t


def sentence(t):
    t = re.sub(r"\s+", " ", t).strip(" .;,")
    return (t[:1].upper() + t[1:] + ("" if t.endswith(("!", "?", ")")) and t.endswith(("!", "?")) else ".")) if t else ""


def short(t, most=230):
    """Whole sentences or clauses up to a length."""
    if len(t) <= most:
        return t
    cut = max(t.rfind(". ", 0, most), t.rfind("; ", 0, most), t.rfind(": ", 0, most) if t.rfind(": ", 0, most) > 90 else -1)
    if cut < 60:
        cut = t.rfind(", ", 0, most)
    return t[:cut].rstrip(" ,;:") + "."


# Said better by hand: (quest, field) -> the sentence; None: another row of the same quest says it already.
HAND = {
    (93606, "how"): None, (93128, "not with"): "The Gelkis and the Magram exclude each other: 500 reputation with yours, 2,500 lost with the other, for each quest. Choose one clan before the first centaur quest.",
    (94670, "chain"): "The arena, in order: Buzzbeak 41, Kronk 42, Bonegnaw 42, Mog'thar 43, three errands for Gobam, Snufflesnout 44, Chub'chob 45. 31,270 XP in all, every fight an elite.",
    (95562, "group"): "Bring a group for Chogg'Zac, a level 41 elite ogre.", (94974, "pays"): "Pays a key that opens a shortcut to the last boss. You don't need one to get in.",
    (94981, "pays"): "Pays a key that opens a shortcut to the last boss. You don't need one to get in.", (197, "how"): "Tethis walks a round that starts about 27, 44: a level 43 elite.",
    (2781, "count"): "Caliph Scorpidsting walks about 62.6, 36.2 at level 46: wait until you're close to that.", (193, "group"): None, (208, "worth it"): None, (684, "group"): "Three players at its level: Marez Cowl, 40, stands in Stromgarde Keep among elites.",
    (685, "group"): "Three players: Otto, 38, and Falconcrest, 40, come together in Stromgarde Keep.", (679, "group"): "Only near its level, and with a group: 25 elites of 38 to 40. Goes with The Real Threat.",
    (680, "group"): "Three players for Or'Kalar, 40. Goes with Call to Arms.", (652, "group"): "Fozruk, 42, walks the west and middle of Arathi with company. Summoning the Princess after it is the reward.", (652, "skip"): None,
    (96381, "runs"): "15 Soldiers, 8 Enchantresses and Tidemistress Ca'zass, the first boss: one run is rarely enough for all the kills.", (96332, "runs"): "15 Soldiers, 8 Enchantresses and Tidemistress Ca'zass, the first boss: one run is rarely enough for all the kills.",
    (4001, "before"): "First Commander Gor'shak, then the quest after it, where waves of guards attack once: everybody ready. That one can't be shared.", (4128, "breadcrumb"): "Only leads to Hurley Blackbreath, which you can take without it.",
    (4133, "breadcrumb"): "Only leads to Lost Thunderbrew Recipe, which you can take without it.", (4324, "breadcrumb"): "Only leads to Ribbly Screwspigot, which you can take without it.",
    (92343, "before"): "First: Beneath Nordrassil, from Jediga in Valormok.", (92344, "before"): "First: Beneath Nordrassil, from Commander Truesong at Talrendis Point.",
    (8460, "needs"): "Open while they still hate you: this and the next three give the first reputation.", (8462, "needs"): None, (8461, "needs"): None, (8465, "needs"): None,
    (6031, "needs"): "Needs Friendly with Timbermaw Hold.", (6032, "needs"): "Needs Friendly with Timbermaw Hold. For tailors.",
    (86796, "before"): "Goes with Master Feardred and Thinning Their Forces.", (81764, "trap"): "Elrick in the Theramore inn attacks. In a group of paladins only one gets the note: the others drop the quest and wait for him to come back.",
    (81765, "trap"): None, (81766, "trap"): None, (8235, "how"): "Pickpocket Forest Oozes in northeast Azshara, 71, 27, then kill them: two chances each.",
    (81924, "where"): "Three shrines: Feralas 58.6, 52.2, the Hinterlands 66.2, 53.1 and Azshara 34.6, 49.0.",
    (81924, "how"): "Feralas: get Shrink from a Gordunni Warlock and take it off with Remove Curse, then poison from a Zukk'ash Wasp and Abolish Poison. Hinterlands: Tranquility, then Hurricane. Azshara: fight the stag at 43, 31 in melee only.",
    (4244, "needs"): None, (4245, "needs"): None, (4496, "slow"): "Slow: about 8 of 100 drop the gland.", (2605, "slow"): "Slow: about 1 in 10 drops the gland. Only with Thistleshrub Valley, same place.",
    (5165, "where"): "All in and around Shadow Hold in Jaedenar: one trip.", (5203, "where"): "All in and around Shadow Hold in Jaedenar: one trip.", (5202, "where"): "All in and around Shadow Hold in Jaedenar: one trip.",
    (4101, "where"): "Blood Amber drops from the plant monsters in Irontree Woods, 57, 18. Opens the salve every corrupted plant needs.", (4102, "where"): "Blood Amber drops from the plant monsters in Irontree Woods, 57, 18. Opens the salve every corrupted plant needs.",
    (5058, "where"): "Diary in the barn, 47.8, 50.7; the wandering skeleton has the outhouse key; at the outhouse, 48.1, 49.7, Farmer Dalson comes out with the key to the cabinet, 47.4, 49.6.",
    (5060, "where"): "Diary in the barn, 47.8, 50.7; the wandering skeleton has the outhouse key; at the outhouse, 48.1, 49.7, Farmer Dalson comes out with the key to the cabinet, 47.4, 49.6.",
    (5050, "where"): "The other half of the charm is on the ghouls of Felstone Field.", (5051, "where"): "The other half of the charm is on the ghouls of Felstone Field.",
    (351, "how"): "The beacon is a rare drop, nothing to look for. The robot starts an escort afterwards.", (485, "how"): "The beacon is a rare drop, nothing to look for. The robot starts an escort afterwards.",
    (98897, "needs"): "Needs 3 Marks of Honor each time.", (98898, "needs"): "Needs 3 Marks of Honor each time.", (98889, "needs"): "Needs 3 Marks of Honor each time.", (98890, "needs"): "Needs 3 Marks of Honor each time.",
    (98904, "needs"): "Level 40 and up: win one match of the Darkspear Islands.", (98907, "needs"): "Level 40 and up: win one match of the Darkspear Islands.",
    (92065, "needs"): None, (98477, "giver"): None, (98476, "giver"): None, (82062, "how"): "Pays a toy and no XP worth it. He's gone about 5 minutes after the first of you walks in.",
    (84124, "how"): "No dungeon needed, for a warrior of 55. The axe is Old Guard Retaliator.", (5001, "order"): "Kill Voone, Omokk and Wyrmthalak only after this and Maxwell's Mission, or it takes more visits.",
    (5382, "order"): "Don't kill Jandice or Kirtonos before their quests are open: between the three you walk out to Eva Sarkhoff each time.", (5742, "needs"): "First Demon Dogs, Blood Tinged Skies and Carrion Grubbage, all three.",
    (8318, "drop"): None, (98067, "how"): "Four clicks around Darnassus, no fight.", (96391, "how"): "Drops from the Dark Iron Spies you kill for Nip 'Em in the Bud, 77.6, 61.5. Then Old Ironforge Incursion in the Hall of Thanes.",
    (95884, "respawn"): None, (98326, "together"): "Take it before the other quest of the Grizzled Den, or you walk that cave twice.", (1025, "count"): None, (1025, "minutes"): "About 50 kills.", (92422, "needs"): "First: Rear Guard Patrol.",
    (95216, "needs"): "First the A Recipe For Death line.", (95682, "needs"): "First: Dragonmaw Rumors, from Zaruk in Hammerfall.", (92457, "needs"): "First: An Alarming Request, from Emissary Jaques in Southshore. Somebody in the group needs the Dalaran Sewer Key.",
    (96984, "needs"): "Level 30. First Prison Break In, Key to the City, Dalaran Patrols and Blood in the Streets, all from Tarren Mill.", (96984, "steps"): "Prison Break In: four Bloodstones from Ricter, Alina, Dermot and Kegan Darkmar in Lordamere Internment Camp. The key to the city lies in Kegan's house, 16.4, 89.3.",
    (92458, "gives"): "Gives the Dalaran Sewer Key as soon as you accept it. First: An Alarming Request, level 30.", (96984, "gives"): "Gives the Dalaran Sewer Key as soon as you accept it.",
    (96393, "needs"): "Have it in the log before you go in, like The Restless Dead and Important Heirlooms.", (95774, "together"): "Goes with Lost in Battle.", (58, "worth it"): "Worth it: all its parts.", (6523, "worth it"): "Worth it. There's an ambush at the end.",
    (253, "group"): "A group, at 30.", (228, "group"): "A group, at 32 and up. He walks the cemetery.", (169, "group"): "Only with a group.", (19, "together"): "Goes with the other quests inside Stonewatch Keep.", (115, "together"): "Goes with the group in Stonewatch Keep.",
    (857, "skip"): "Skip it, or bring a group at 30: it's inside Bael Modan.", (2880, "skip"): "Only the first hand-in is worth it.", (7862, "skip"): "About 80 elites: only with a group in Jintha'Alor anyway.", (7862, "group"): None,
    (7816, "solo"): "Alone at 48: Gammerita swims about 80.4, 58.2.", (2863, "minutes"): "There's a clock of one hour on it.", (7003, "together"): "Goes with Mountain Giant Muisek: the shrinker makes the giants manageable alone.",
    (1169, "solo"): "Alone at 43: 15 tongues and 15 hearts.", (608, "group"): "Bring a friend.", (348, "group"): "Bring a group.", (8551, "group"): "Bring a group, at 45 and up.", (630, "skip"): "Wait until 50: King Mukla is 51.", (630, "group"): None,
    (8554, "skip"): None, (1198, "order"): "You can do Blackfathom Villainy without it.", (96321, "main chain"): "The long story of Hyjal starts here: a dozen quests, through Moonglade, to Return to Jereman.",
    (92833, "how"): "Use the staff on Ve'han before the fight: it strips his power. A level 60 elite: bring a group.", (91564, "worth it"): "Everything it asks for can be bought: do that before you walk in, there's no auction house in Hyjal.",
    (92189, "worth it"): "Everything it asks for can be bought: do that before you walk in, there's no auction house in Hyjal.", (90854, "worth it"): "Everything it asks for can be bought: do that before you walk in, there's no auction house in Hyjal.",
    (95769, "worth it"): "Everything it asks for can be bought: do that before you walk in, there's no auction house in Hyjal.", (202, "group"): "Bring a group: 10 elites stand before Kurzen.", (208, "group"): "Pays a bow or rifle. First the last Panther, Tiger and Raptor Mastery.",
    (197, "group"): "Opens Big Game Hunter with the other two.", (7861, "group"): "Bring a group: Hexx is 51, with 20 elite guards.", (7846, "group"): "Bring a group: Hitah'ya is 51. Goes with the wanted poster for Hexx.",
    (95991, "one player"): "Alone at 42: stay on the bank and shoot, his bite slows you by 70% for 8 seconds.", (95992, "one player"): "Alone at 42: stay on the bank and shoot, his bite slows you by 70% for 8 seconds.",
    (92065, "needs before"): "First the line that starts with Report to Rageroar, from Ekkal, 42.0, 38.9.", (2770, "needs"): "Bring the Mallet of Zul'Farrak: it calls Gahz'rilla.", (3447, "steps"): None, (98815, "worth it"): "1,150 XP: only when you go in anyway.",
    (168, "worth it"): "Little XP: only when you're in the mine for Oh Brother... anyway.", (96381, "objective"): None, (95772, "objective"): "Find Daewyn Songblade's body in the Excavation Site.", (7028, "count"): None,
    (99201, "level 60 riding"): None, (97174, "Horde paladin mount"): "The Forsaken charger: about 566 gold in fees and goods, then Stratholme, Dire Maul West and Scholomance.", (97175, "conflict"): None,
    (3521, "x"): None, (96772, "before"): "Open from level 46, two before the other Alcaz quests: Archmage Lan'dalock by Dalaran, 15.3, 73.9.", (1707, "skip"): "Pays no XP any more.", (95033, "skip"): "Only when you go to Feralas anyway: it just sends you to Witch Doctor Uzer'i in Camp Mojache.",
    (90, "skip"): "Only when you carry the Stormwind Seasoning Herbs already.", (1058, "skip"): "Only when you're on Stonetalon Peak anyway.", (146, "skip"): "Only when you go there anyway.", (3520, "skip"): "Only when you go on to Zul'Farrak.",
    (1203, "skip"): "Only when you make the blade yourself or buy it.", (98418, "not_worth"): "Skip it for speed: the Betrayers are few and heal themselves.", (96877, "respawn"): "He's slow to come back, in a cove at 40.4, 30.0.",
    (97327, "worth it"): "Worth it: everything in the hold drops them, 13,200 XP once.", (92910, "drop"): "Rare: from most golems of Westfall, not from Harvest Reapers.", (99257, "group"): "The Depleted Crystal Heart drops for everyone in the group.",
    (98903, "objective"): "Win one match of the Darkspear Islands.", (1956, "note"): "The staff and orb line has a level 40 elite within 3 minutes and 12 Mana Surges within 10: better at 40 than at 35.",
    (7638, "cost of the whole charger chain"): "The whole charger line costs two payments of 150 gold plus materials.", (97175, "cost"): "Costs a donation of 150 gold.", (97179, "cost"): "Costs 40 Runecloth, 6 Arcanite Bars, 10 Arthas' Tears, 5 Stratholme Holy Water and 150 gold.",
}
for i in range(99202, 99210):
    HAND[(i, "level 60 riding")] = None
HAND[(99201, "level 60 riding")] = "1,000 gold, 900 when your home city honors you. Then the epic mount quest beside it."
for i in range(99202, 99210):
    HAND[(i, "level 60 riding")] = HAND[(99201, "level 60 riding")]
for i in (92414, 92456, 92489, 96986, 96988, 96987):
    HAND[(i, "needs")] = "Somebody in the group needs the Dalaran Sewer Key."
for i in (98904, 98905, 98906, 98907, 98908):
    HAND[(i, "objective")] = "Win one match of the Darkspear Islands."
for i in (98969, 98970, 98974, 98979, 98981, 99004, 99008, 99010, 99015, 99019, 99020, 99025, 99027, 99030, 99033, 99036, 99039, 99042):
    HAND[(i, "raid quest")] = "For raiders: it wants a raid drop first."


def note(r):
    """(when, sentence) for a row of advice, or (None, why it isn't said)."""
    i, field = int(r["id"]), r["field"]
    when = WHEN.get(field)
    if (i, field) in HAND:
        t = HAND[(i, field)]
        return (when or "g", t) if t else (None, "another row of the same quest says it")
    if when is None:
        return None, "about our data, not advice"
    if r["sure"] == "no":
        return None, "hearsay: one player or page, nothing behind it"
    v = tidy(r["value"], i)
    return when, short(sentence(lead(field, v) + v))
