#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rp5c15 lockstep: rtl/rtc/rp5c15.vhd against upstream's, for a clock that divides into 16 Hz and one that
# does not. Prints PASS and exits 0, or FAIL and exits 1.
cd "$(dirname "$0")/../.." || exit 1
W=build/sim/rtc
R=../../..
NVC=${NVC:-$(pwd)/tools/nvc/PFiles/NVC/bin/nvc.exe}; [ -x "$NVC" ] || NVC=nvc   # NVC, a local install, or nvc on the PATH
UP=$R/upstream/X68000_MiSTer/rtl/rtc
rm -rf "$W"; mkdir -p "$W"; cd "$W" || exit 1
"$NVC" --std=2008 --work=up:up -a $UP/rtcbody.vhd $UP/rp5c15.vhd > analyse.out 2>&1 || { cat analyse.out; echo FAIL; exit 1; }
"$NVC" --std=2008 -L . --work=work:work -a $UP/rtcbody.vhd $R/rtl/rtc/rp5c15.vhd $R/sim/rtc/tb_rp5c15_lockstep.vhd \
    >> analyse.out 2>&1 || { cat analyse.out; echo FAIL; exit 1; }
rc=0
for F in 10000 10007; do
    for SEED in 1 2; do
        "$NVC" --std=2008 -L . --work=work:work -e --jit tb_rp5c15_lockstep -gCLKFREQ=$F -gSEED=$SEED -r \
            > sim_${F}_$SEED.out 2>&1 || rc=1
        echo "clkfreq $F seed $SEED: $(grep -o 'checks [0-9]* mismatches [0-9]*' sim_${F}_$SEED.out)"
        grep -q "checks [1-9][0-9]* mismatches 0" sim_${F}_$SEED.out || rc=1
    done
done
[ $rc = 0 ] && echo PASS || echo FAIL
exit $rc
