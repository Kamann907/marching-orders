#!/usr/bin/env python3
"""Which creatures can be skinned: tools/skinnable.txt, for tools/gen_gold.py.

    python3 -I tools/gen_skinnable.py /path/to/classic.sql.gz tools/skinnable.txt

(classic.sql.gz: github.com/cmangos/classic-db, Full_DB, GPL-3.0.) A creature with a skinning table there isn't enough: Dec 23,
"Giant Plains Creepers can't be skinned" (one spider out of 81 had one, a single row "Heavy Leather 100%", where every creature that
really was skinned has two to six rows with odd percentages). So what's left out: families nobody can skin, tables somebody filled in
by hand for a whole group of creatures, and fish.
"""
import collections, gzip, re, sys

NEVER = {3, 7, 8, 26}  # spiders, carrion birds, crabs, owls
BY_HAND = range(100001, 100008)  # one table for thirty creatures from a sprite to a raid boss
SURE = {"Highperch Soarer"}  # in one of those tables, but the other wyverns of its rock have real ones
FISH = "17057"  # Shiny Fish Scales: the frenzies, under water and no leather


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
            m = re.match(r"INSERT INTO `(creature_template|skinning_loot_template)` ", line)
            if m:
                data[m.group(1)] += rows(line)
loot = collections.defaultdict(list)
for r in data["skinning_loot_template"]:
    r = dict(zip(columns["skinning_loot_template"], r))
    loot[int(r["entry"])].append((r["item"], float(r["ChanceOrQuestChance"])))

ids, out, last = [], collections.Counter(), 0
for r in data["creature_template"]:
    r = dict(zip(columns["creature_template"], r))
    n, table = int(r["Entry"]), int(r["SkinningLootId"])
    last = max(last, n)
    if not table or r["CreatureType"] == "8":  # (critters)
        continue
    if int(r["Family"]) in NEVER:
        out["never"] += 1
    elif table in BY_HAND and r["Name"] not in SURE:
        out["by hand"] += 1
    elif not loot[table] or all(item == FISH for item, _ in loot[table]):
        out["fish or nothing"] += 1
    else:
        ids.append(n)
ids.sort()
lines, line = [], ""
for n in ids:
    if len(line) + len(str(n)) > 148:
        lines.append(line)
        line = ""
    line += (" " if line else "") + str(n)
lines.append(line)
with open(sys.argv[2], "w", encoding="utf-8") as f:
    f.write(f"""# Creature ids that can be skinned on the original game, read from CMaNGOS classic-db (GPL-3.0, github.com/cmangos/classic-db)
# by tools/gen_skinnable.py, which says what's left out and why. Ids up to {last} that aren't here can't be skinned, or nobody knows;
# ids above that are Forever's own creatures, and tools/gen_gold.py goes by their names.
""")
    f.write("\n".join(lines) + "\n")
print(len(ids), "can be skinned; left out:", dict(out), "; ids up to", last)
