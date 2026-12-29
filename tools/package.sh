#!/usr/bin/env bash
# Runs the offline tests, then builds .release/Wayfarer-v<version>.zip containing only the addon files.
set -euo pipefail
cd "$(dirname "$0")/.."
lua5.1 tests/run.lua
# and a loop for every level, on both sides: nothing too dangerous, nothing far off for little (AUDIT=0 leaves it out)
if [ "${AUDIT:-1}" = 1 ]; then lua5.1 tools/audit.lua . Alliance & a=$!; lua5.1 tools/audit.lua . Horde; wait $a; fi
version=$(sed -n 's/^## Version: *//p' Wayfarer.toc | tr -d '\r')
out=.release/Wayfarer
rm -rf .release && mkdir -p "$out"
cp Wayfarer.toc LICENSE Bindings.xml "$out"/
cp -r Core UI Media Data "$out"/   # (not Routes: the old fixed lists, kept for the tests of the step engine)
(cd .release && zip -qr "Wayfarer-v$version.zip" Wayfarer)
echo "Built .release/Wayfarer-v$version.zip"
