#!/usr/bin/env python3
"""The XP of dungeon quests, after tools/gen_quests.py:

    python3 -I tools/fix_xp.py /path/to/QuestieDB Data/Quests.lua Data/QuestsHorde.lua Data/QuestXP.lua

Forever pays a bonus for quests done in a dungeon, and QuestieDB has none of those numbers: its XP from the game (xpDB-traces.lua)
leaves out every quest that paid different amounts. Dec 23, checked against 25 dungeon hand-ins of our own: the 5 that are in there paid
exactly that, the 20 that aren't paid 1.7 to 3.8 times the old game's number. So: flag x = the number is right as it is (it's in there,
or tools/seen_xp.txt or tools/web_xp.txt has the real one), flag b = a dungeon quest although nothing in the data says so. Core/Quests.lua doubles the rest.
"""
import re, sys

# done in a dungeon or at its door, by their names and places on the old game; not in the traces either
BONUS = {17, 214, 373, 704, 709, 722, 959, 962, 1098, 1113, 1198, 1360, 1486, 2198, 2200, 2202, 2278, 2283, 2284, 2342, 2361, 2398, 2922, 2926,
         2928, 2945, 2947, 2949, 2952, 3523, 3525, 3981, 4004, 4241, 4242, 4264, 4286, 4324, 4341, 4363, 4605, 4866, 4981, 4983, 5047, 5089,
         5103, 5125, 5160, 5262, 5463, 5505, 5511, 5526, 5722, 5724, 6521, 6522, 6626, 6922, 6981, 7028, 7066, 7067, 7068, 7070, 7201, 7877}
db, files = sys.argv[1], sys.argv[2:]
with open(db + "/support/Forever/QuestXP/xpDB-traces.lua", encoding="utf-8") as f:
    traced = {int(q) for q in re.findall(r"db\[(\d+)\] = \{", f.read())}
with open(__file__.rsplit("/", 1)[0] + "/seen_xp.txt", encoding="utf-8") as f:
    seen = {int(line.split()[0]): int(line.split()[1]) for line in f if line.strip() and not line.startswith("#")}
with open(__file__.rsplit("/", 1)[0] + "/web_xp.txt", encoding="utf-8") as f:
    web = {int(line.split()[0]): int(line.split()[1]) for line in f if line.strip() and not line.startswith("#")}
for path in files:
    with open(path, encoding="utf-8") as f:
        text = f.read()
    n = {"x": 0, "b": 0, "seen": 0, "web": 0}

    def line(m):
        q, name, level, low, xp, flags, rest = int(m[1]), m[2], m[3], m[4], m[5], m[6].replace("x", "").replace("b", ""), m[7]
        if q in seen:
            xp, flags = str(seen[q]), flags + "x"
            n["seen"] += 1
        elif q in web and ("d" in flags or q in BONUS or int(xp or 0) == 0):
            xp, flags = str(web[q]), flags.replace("g", "") + "x"
            n["web"] += 1
        elif "d" in flags and q in traced:
            flags += "x"
            n["x"] += 1
        elif "d" not in flags and q in BONUS and q not in traced:
            flags += "b"
            n["b"] += 1
        return '[%d]="%s^%s^%s^%s^%s^%s"' % (q, name, level, low, xp, flags, rest)

    if path.endswith("QuestXP.lua"):
        def pair(m):
            q = int(m[1])
            if q not in seen:
                return m[0]
            n["seen"] += 1
            return "[%d] = { %d, %s }" % (q, seen[q], m[3])
        text = re.sub(r"\[(\d+)\] = \{ (\d+), (\d+) \}", pair, text)
    else:
        text = re.sub(r'\[(\d+)\]="([^"^]*)\^([^"^]*)\^([^"^]*)\^([^"^]*)\^([^"^]*)\^([^"]*)"', line, text)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
    print(path, n)
