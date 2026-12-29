#!/usr/bin/env python3
"""Takes the profession trainers who don't teach a rank off its list, after tools/gen_prof_trainers.py:

    python3 -I tools/check_prof_trainers.py /path/to/classic.sql.gz Data/ProfTrainers.lua

(classic.sql.gz: github.com/cmangos/classic-db, Full_DB, GPL-3.0.) What's Training lists a trainer under every rank of his profession.
Dec 23, on Forever: "the leatherworking trainer you sent me to was too high of a level" (Drakk Stonehand, listed for Journeyman, teaches
nothing below 200). The old game's own trainer lists have who teaches what: a trainer they know is kept for the ranks they give him,
one they don't know (Forever's new ones) stays as he was.
"""
import collections, gzip, re, sys

STEP = {(50, 10): 2, (125, 20): 3, (200, 35): 4}  # the skill and the level a craft's next rank takes
FIRST = {"Alchemist", "Blacksmith", "Enchanter", "Engineer", "Leatherworker", "Tailor"}
GATHER = {"Herbalism", "Mining", "Skinning", "Fishing", "First Aid", "Cooking"}
AT = {1: 0, 2: 50, 3: 125, 4: 200}
KIND = {"Alchemy": "Alchem", "Blacksmithing": "Blacksmith|Crafter|Weapon|Armor", "Enchanting": "Enchant", "Engineering": "Engineer", "Leatherworking": "Leatherwork",
        "Tailoring": "Tailor", "Herbalism": "Herbal", "Mining": "Min(er|ing)", "Skinning": "Skinn", "Fishing": "Fish", "First Aid": "First Aid|Physician|Surgeon",
        "Cooking": "Cook"}


def rows(line):
    i, out = line.index("VALUES") + 6, []
    while True:
        i = line.find("(", i)
        if i < 0:
            return out
        i, row, cur, quoted = i + 1, [], [], False
        while True:
            ch = line[i]
            if quoted:
                if ch == "\\":
                    cur.append(line[i + 1])
                    i += 1
                elif ch == "'":
                    quoted = False
                else:
                    cur.append(ch)
            elif ch == "'":
                quoted = True
            elif ch in ",)":
                row.append("".join(cur))
                cur = []
                if ch == ")":
                    out.append(row)
                    break
            else:
                cur.append(ch)
            i += 1


columns, data, table = collections.defaultdict(list), collections.defaultdict(list), None
with gzip.open(sys.argv[1], "rt", encoding="utf-8", errors="replace") as f:
    for line in f:
        m = re.match(r"CREATE TABLE `(\w+)`", line)
        if m:
            table = m.group(1)
        elif table and re.match(r"  `([^`]+)`", line):
            columns[table].append(re.match(r"  `([^`]+)`", line).group(1))
        else:
            m = re.match(r"INSERT INTO `(creature_template|npc_trainer|npc_trainer_template)` ", line)
            if m:
                data[m.group(1)] += rows(line)
teaches = {t: collections.defaultdict(list) for t in ("npc_trainer", "npc_trainer_template")}
for t in teaches:
    for r in data[t]:
        r = dict(zip(columns[t], r))
        teaches[t][r["entry"]].append((int(r["reqskillvalue"]), int(r["reqlevel"]), r["spell"]))
people = {}
for r in data["creature_template"]:
    r = dict(zip(columns["creature_template"], r))
    spells = teaches["npc_trainer"][r["Entry"]] + (teaches["npc_trainer_template"][r["TrainerTemplateId"]] if r["TrainerTemplateId"] != "0" else [])
    if spells:
        people.setdefault(r["Name"], (r["SubName"], spells))
# the spells that teach a craft's ranks: whoever has them with their usual skill and level gives them away for the others
rank_of = {"12181": 4}  # (Artisan Tailoring: Timothy Worthington's list has it without a level)
for title, spells in people.values():
    for skill, level, spell in spells:
        if (skill, level) in STEP:
            rank_of[spell] = STEP[(skill, level)]


def can(prof, rank, name):
    if name not in people:
        return True
    title, spells = people[name]
    if not re.search(KIND[prof], title):
        return False  # (a mining trainer under Alchemy)
    if prof in GATHER:
        return any(skill == AT[rank] for skill, _, _ in spells)
    if rank == 1:
        return min(skill for skill, _, _ in spells) <= 1
    return any(rank_of.get(spell) == rank for _, _, spell in spells)


out, prof, rank, gone, kept = [], None, None, collections.defaultdict(list), 0
with open(sys.argv[2], encoding="utf-8") as f:
    for line in f:
        m = re.match(r'\s*\["([^"]+)"\] = \{', line)
        if m:
            prof = m.group(1)
        m = re.match(r"\s*\[(\d)\] = \{", line)
        if m:
            rank = int(m.group(1))
        m = re.match(r'\s*\{ "([^"]+)", "([^"]+)", \d+, [\d.]+, [\d.]+', line)
        if m and prof and not can(prof, rank, m.group(1)):
            gone[(prof, m.group(1), m.group(2))].append(rank)
            continue
        kept += bool(m)
        out.append(line)
text = "".join(out)
note = "-- Checked by tools/check_prof_trainers.py against what each of them taught in the old game (CMaNGOS classic-db, GPL-3.0).\n"
if note not in text:
    text = text.replace("local _, ns = ...\n", note + "local _, ns = ...\n", 1)
with open(sys.argv[2], "w", encoding="utf-8") as f:
    f.write(text)
print(kept, "kept;", sum(map(len, gone.values())), "taken off:")
for (p, n, where), ranks in sorted(gone.items()):
    print("  %-15s %-24s %-34s %s" % (p, n, where, ranks))
