#!/bin/bash
# Bakes Data/Ways0.lua, Data/Ways1.lua and Data/Ways2991.lua (about two minutes). Needs g++, zlib, python3 and lua5.1 (liblua5.1-0-dev
# for the pretend player).
#   tools/ways/bake.sh /path/to/shortest-path-forever /path/to/QuestieDB /path/to/classic.sql.gz [work folder]
# (classic.sql.gz: github.com/cmangos/classic-db, Full_DB)
# Then try it, from the work folder: ./walk 0 1000 1 <repo>/Data/Ways0.lua 40 [one trip]
# (a pretend player who does what the arrow says, a thousand trips; ARROW=1: without the dots ahead; WAYS_LUA=<another Core/Ways.lua>).
set -e
cd "$(dirname "$0")/../.."
SPF=$1 QDB=$2 CDB=$3 WORK=${4:-/tmp/ways}
mkdir -p "$WORK"
python3 -I tools/ways/unpack.py "$SPF" "$WORK"
python3 -I tools/ways/places.py "$QDB" "$SPF" "$WORK" "$CDB"
cp tools/ways/built.txt "$WORK/"
g++ -O3 -march=native -std=c++17 -o "$WORK/bake" tools/ways/bake.cpp -lz
g++ -O3 -march=native -std=c++17 -o "$WORK/walk" tools/ways/walk.cpp -llua5.1 -lz
REPO=$PWD
OUT=$PWD/Data
cd "$WORK"
for c in 0 1; do ./bake $c 200 1.12 "$OUT/Ways$c.lua" "" places$c.txt 2>&1 | tail -n 1; done
./bake 2991 200 1.12 "$OUT/Ways2991.lua" 2>&1 | tail -n 1
cd "$REPO"
for c in 0 1; do lua5.1 tools/ways/places_fix.lua $c "$OUT/Ways$c.lua" "$WORK/places$c.txt"; done
