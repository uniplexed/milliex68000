#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Floppy lockstep: fdu against upstream's bit-level path (FDCs + diskemu) on one seeded command
# stream. Analyses everything from scratch, runs tb_lockstep once per side (in parallel), compares
# the two transcripts and the images each side wrote back.
# usage: sh sim/fdd/run_lockstep.sh <seed> <commands> [work dir suffix [extra generics, e.g. -gMTPCT=100]]
# Prints PASS and exits 0, or prints FAIL and exits 1.
[ $# -ge 2 ] || { echo "usage: run_lockstep.sh <seed> <commands>"; exit 2; }
SEED=$1
N=$2
cd "$(dirname "$0")/../.." || exit 1
W=build/sim/fdd/lockstep_$SEED$3
[ $# -ge 3 ] && shift 3 || shift $#
R=../../../..
NVC=${NVC:-$(pwd)/tools/nvc/PFiles/NVC/bin/nvc.exe}; [ -x "$NVC" ] || NVC=nvc   # NVC, a local install, or nvc on the PATH
UP=$R/upstream/X68000_MiSTer/rtl
S=$R/sim/fdd
fail() { echo FAIL; exit 1; }
rm -rf "$W"
mkdir -p "$W"
python sim/fdd/mk_images.py "$W" || fail
cd "$W" || fail
# VHDL-2008: upstream diskemu has expressions in port maps
"$NVC" --std=2008 --work=work:work -a --relaxed \
    $S/sim_dpssram.vhd $S/sim_altram.vhd \
    $UP/LIB/CRCGENN.vhd $UP/LIB/signext.vhd $UP/LIB/sftgen.vhd $UP/LIB/sftdiv.vhd \
    $UP/LIB/digifilter.vhd $UP/LIB/clktx.vhd $UP/LIB/delayon.vhd \
    $UP/FDC/FDC_timing.vhd $UP/FDC/FDC_sectinfo.vhd $UP/FDC/fmdem.vhd $UP/FDC/fmmod.vhd \
    $UP/FDC/mfmdem.vhd $UP/FDC/mfmmod.vhd $UP/FDC/headseek.vhd $UP/FDC/nrdet.vhd \
    $UP/FDC/FDCs.vhd $UP/FDC/FDtiming.vhd \
    $UP/diskemu/wrotecont.vhd $UP/diskemu/sramcont.vhd $UP/diskemu/sasidev.vhd \
    $UP/diskemu/tracktable.vhd $UP/diskemu/mkgapsync.vhd $UP/diskemu/FDemu.vhd \
    $UP/diskemu/diskemu.vhd \
    $UP/FDC_xdf/seekcont.vhd $UP/diskemu_xdf/heademu.vhd \
    $R/rtl/fdd/fdu_fdc.vhd $R/rtl/fdd/fdu.vhd $S/tb_lockstep.vhd > analyse.out 2>&1 || { tail -20 analyse.out; fail; }
# the two sides are independent simulations of the same stream: run them in parallel
for SIDE in 0 1; do
    rm -rf s$SIDE; mkdir s$SIDE; cp -r work s$SIDE/; cp test.d88.txt s$SIDE/
    (cd s$SIDE && "../$NVC" --std=2008 -H 1g --ieee-warnings=off --work=work:work -e --jit tb_lockstep \
        -gSEED="$SEED" -gNCMD="$N" -gSIDE=$SIDE "$@" -r > sim.out 2>&1) &
done
wait
grep -hE '^\*\* (Error|Fatal)' s0/sim.out s1/sim.out
python "$R/sim/fdd/cmp_lockstep.py" s0 s1 || fail
echo PASS
exit 0
