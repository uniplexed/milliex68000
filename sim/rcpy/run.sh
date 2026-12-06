#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rastercopy against the memory side's request protocol, random start/stop (tb_rcpy.vhd).
# usage: sh sim/rcpy/run.sh [rastercopy.vhd] [seeds]; default rtl/video/rastercopy.vhd, seeds "1 2 3 4"
# Prints PASS and exits 0, or FAIL and exits 1.
cd "$(dirname "$0")/../.." || exit 1
R=../../../..
NVC=${NVC:-$(pwd)/tools/nvc/PFiles/NVC/bin/nvc.exe}; [ -x "$NVC" ] || NVC=nvc   # NVC, a local install, or nvc on the PATH
F=${1:-rtl/video/rastercopy.vhd}
case "$F" in /*|?:*) ;; *) F=$R/$F;; esac
ok=1
for s in ${2:-1 2 3 4}; do
    W=build/sim/rcpy/s$s; rm -rf "$W"; mkdir -p "$W"
    (cd "$W" && "$NVC" --std=1993 -a --relaxed "$F" $R/sim/rcpy/tb_rcpy.vhd -e tb_rcpy -gSEED=$s -r > run.out 2>&1)
    grep -E "blocks|PASS|FAIL" "$W/run.out" | head -4
    grep -q "PASS" "$W/run.out" && ! grep -q "FAIL" "$W/run.out" || ok=0
done
[ $ok = 1 ] && { echo PASS; exit 0; }
echo FAIL; exit 1
