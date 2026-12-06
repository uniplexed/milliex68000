#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Lockstep bench: upstream DMA63450 against rtl/dma.
# usage: run.sh <seed> <clocks> [cemode [rtl dir]]
#   cemode 0: ce high, with random low stretches (default); 1: ce one clock in four, as sys_ce in the core.
#   rtl dir: where dmach.vhd and DMA63450.vhd come from (default rtl/dma; sim/mutants.sh passes a mutant).
# Each seed and mode analyses into its own build/sim_dma/<mode>_<seed>, so seeds can run in parallel.
# Prints PASS (from the bench) and exits 0, or prints FAIL and exits 1.
[ $# -ge 2 ] || { echo "usage: run.sh <seed> <clocks> [cemode [rtl dir]]"; exit 2; }
CEMODE=${3:-0}
cd "$(dirname "$0")/../.." || exit 1
ROOT=$(pwd)
RTL=${4:-rtl/dma}
case $RTL in /*) ;; *) RTL=$ROOT/$RTL;; esac
NVC=${NVC:-$(pwd)/tools/nvc/PFiles/NVC/bin/nvc.exe}; [ -x "$NVC" ] || NVC=nvc   # NVC, a local install, or nvc on the PATH
UP=$ROOT/upstream/X68000_MiSTer/rtl
S=$ROOT/sim/dma
W=build/sim_dma/ce${CEMODE}_$1
fail() { echo FAIL; exit 1; }
rm -rf "$W"
mkdir -p "$W"
cd "$W" || fail
# relative --work: the Windows NVC does not get a POSIX path converted after the "work:" prefix
"$NVC" --std=1993 --work=work:work -a --relaxed "$UP/LIB/g_srff.vhd" $S/dma1ch_orig.vhd $S/DMA63450_orig.vhd \
    "$RTL/dmach.vhd" "$RTL/DMA63450.vhd" $S/tb_lockstep.vhd || fail
"$NVC" --std=1993 --work=work:work -e tb_lockstep -gSEED=$1 -gNCYC=$2 -gCEMODE=$CEMODE || fail
OUT=$("$NVC" --std=1993 --work=work:work -r --ieee-warnings=off tb_lockstep 2>&1)
RC=$?
echo "$OUT"
[ $RC -eq 0 ] && echo "$OUT" | grep -q '^PASS' || fail
