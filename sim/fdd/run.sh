#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Floppy bench: analyse everything from scratch, build the test images, run one scenario of tb_fdu.
# usage: sh sim/fdd/run.sh <scenario> [extra nvc generics, e.g. -gDUT=1]
# Prints PASS and exits 0, or prints FAIL and exits 1.
[ $# -ge 1 ] || { echo "usage: run.sh <scenario> [generics]"; exit 2; }
SCEN=$1; shift
cd "$(dirname "$0")/../.." || exit 1
W=build/sim/fdd/$SCEN
R=../../../..
NVC=${NVC:-$(pwd)/tools/nvc/PFiles/NVC/bin/nvc.exe}; [ -x "$NVC" ] || NVC=nvc   # NVC, a local install, or nvc on the PATH
UP=$R/upstream/X68000_MiSTer/rtl
S=$R/sim/fdd
fail() { echo FAIL; exit 1; }
rm -rf "$W"
mkdir -p "$W"
python sim/fdd/mk_images.py "$W" || fail
cd "$W" || fail
"$NVC" --std=1993 --work=work:work -a --relaxed \
    $S/sim_dpssram.vhd $S/t_dp.vhd \
    $UP/LIB/sftdiv.vhd $UP/FDC_xdf/seekcont.vhd $UP/diskemu_xdf/heademu.vhd \
    $UP/FDC/FDC_sectinfo.vhd $S/sim_fdc_mister.vhd $UP/diskemu_xdf/fdc_calclba.vhd \
    $UP/diskemu/sramcont.vhd $S/sim_diskemu_misterFDC.vhd \
    $R/rtl/fdd/fdu_fdc.vhd $R/rtl/fdd/fdu.vhd $S/tb_fdu.vhd || fail
OUT=$("$NVC" --std=1993 -H 128m --ieee-warnings=off --work=work:work -e --jit tb_fdu -gSCEN="$SCEN" "$@" \
    -r --stop-time=${STOP:-6000ms} 2>&1)
echo "$OUT" | grep -v '^\*\* Note: tbl ' > "$SCEN.out"
echo "$OUT" | grep -E '^(CHECK|PASS|FAIL)'
echo "$OUT" | grep -q '^FAIL' && fail
echo "$OUT" | grep -q '^PASS' || fail
exit 0
