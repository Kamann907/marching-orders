#!/usr/bin/env python3
"""Dev-only: gathers every game function and picture Wayfarer asks for, and writes the names into UI/Tour.lua. The picture run looks
them up in the real game and saves what's missing (char.tour.lacks). Run from the repo: python3 tools/needs.py"""
import glob, re, subprocess

code = {}
for p in glob.glob('Core/*.lua') + glob.glob('UI/*.lua') + glob.glob('Data/*.lua'):
    if re.search(r'Quests|Ways|Alliance|Horde', p): continue
    s = open(p).read()
    if p == 'UI/Tour.lua': s = re.sub(r'-- needs:.*?-- end of needs', '', s, flags=re.S)
    code[p] = re.sub(r'--[^\n]*', '', s)
lint = subprocess.run(['luacheck', 'Core', 'UI', '--no-color', '--std', 'lua51'], capture_output=True, text=True).stdout
calls = set(re.findall(r"accessing undefined variable '?(\w+)", lint)) - {'S', 'bit', 'WayfarerDB', 'WayfarerCharDB', 'WayfarerToasts'}
calls = {c for c in calls if not re.match(r'(QuestieConfig|EnhanceQoLDB|RXPCTrackingData|Auctionator|C_[A-Za-z]+)$', c)}
OLD = set("""BOOKTYPE_PET ClassTrainerFrame EquipItemByName BOOKTYPE_SPELL C_LegacySystem.GetCurrentLegacyPoints C_SpecializationInfo.GetSpecializationInfoForClassID ContainerIDToInventoryID CraftFrame
EncounterJournal GetCoinTextureString GetContainerItemID GetContainerItemInfo GetContainerItemLink GetContainerNumFreeSlots GetContainerNumSlots GetCraftDisplaySkillLine
GetCraftInfo GetFactionInfoByID GetItemCooldown GetItemCount GetItemIcon GetItemInfo GetItemInfoInstant GetItemSpell GetItemStats GetMerchantItemInfo GetNumCrafts
GetNumSkillLines GetNumSpellTabs GetNumTalents GetNumTalentTabs GetNumTradeSkills GetPetFoodTypes GetPetHappiness GetQuestGreenRange GetSkillLineInfo GetSpellBookItemName
GetSpellInfo GetSpellLevelLearned GetSpellTabInfo GetSpellTexture GetTalentInfo GetTradeSkillInfo GetTradeSkillLine GetUnspentTalentPoints HasPetSpells IsAddOnLoaded
MAX_CHARACTER_MACROS ProfessionsFrame TradeSkillFrame UnitCharacterPoints UseContainerItem""".split())
art, files = set(), set()
for p, s in code.items():
    if not p.startswith('Data'):
        calls |= {a + '.' + b for a, b in re.findall(r'\b(C_[A-Za-z]+)\.([A-Z][A-Za-z]+)\b', s)}
        for short, full in re.findall(r'local (\w+) = (C_[A-Za-z]+)[ \n]', s): # local SB = C_SpellBook
            if len(re.findall(r'local [^=\n]*\b%s\b[^=\n]*=' % short, s)) == 1: calls |= {full + '.' + b for b in re.findall(r'(?<![\w.])%s\.([A-Z][A-Za-z]+)\b' % short, s)}
    art |= {n for n in re.findall(r'(?:K\.Atlas\([^,()]+(?:\([^()]*\))?,\s*|atlas = )"([^"]+)"', s) if n[-1] not in '-_'}
    art |= {'crosshair_%s_64' % n for n in re.findall(r'\bCursor\("(\w+)"', s)} | set(re.findall(r'HeadButton\("([^"]+)"', s))
    for f in re.findall(r'"(Interface\\\\[^"%]+)"', s):
        f = f.replace('\\\\', '/')
        if f[-1] not in '/_-' and 'AddOns/Wayfarer' not in f: files.add(f)
    files |= {'Interface/Icons/' + n for n in re.findall(r'\b(?:Icon|K\.Path|Path)\("([A-Za-z]\w+)"\)', s)}

calls -= OLD

def lua(names, width=150):
    lines, line = [], ''
    for n in sorted(names, key=str.lower):
        if len(line) + len(n) + 1 > width: lines.append(line); line = ''
        line += (' ' if line else '') + n
    lines.append(line)
    return '\n'.join('\t\t.. "%s "' % l if i else '\t\t"%s "' % l for i, l in enumerate(lines))

t = open('UI/Tour.lua').read()
block = ('-- needs: written by tools/needs.py\nlocal NEEDS = {\n\tcalls =\n%s,\n\tart =\n%s,\n\tfiles =\n%s,\n}\n-- end of needs' %
         (lua(calls), lua(art), lua({f.replace('Interface/', '', 1) for f in files})))
t, n = re.subn(r'-- needs:.*?-- end of needs', lambda _: block, t, flags=re.S)
assert n == 1, 'no place for the list in UI/Tour.lua'
open('UI/Tour.lua', 'w').write(t)
print(len(calls), 'functions,', len(art), 'pictures by name,', len(files), 'by file')
