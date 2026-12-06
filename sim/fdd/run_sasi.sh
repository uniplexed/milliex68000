#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SASI/SxSI/SRAM bench of the residual diskemu (tb_sasi): upstream's diskemu (library work) in lockstep with
# the one the core builds (library pocket), one scenario.
# usage: sh sim/fdd/run_sasi.sh <sasi_read|sasi_write|sxsi_rw|sram_ls|sasi_race|sxsi_race|sasi_rmw> [pocket diskemu.vhd [generics]]
# The pocket side defaults to rtl/disk/diskemu.vhd when it exists, else upstream's (the bench run before the
# core had its own copy). Prints PASS and exits 0, or prints FAIL and exits 1.
# One clock drives diskemu's fclk, sclk and rclk (40 MHz, sys_ce one in four). In X68K_top they are fdcclk, sysclk
# and ramclk, but everything rtl/disk/diskemu.vhd keeps runs on sclk: fclk fed only FDemu and rclk only fecbuf's
# second port, both deleted with the D88 path. Upstream's copy (library work) still has them, driven by the same
# idle inputs, so they cannot reach a compared output. Revisit if a process on fclk or rclk comes back.
# Mutation self-checks of this bench: sim/mutants.sh.
[ $# -ge 1 ] || { echo "usage: run_sasi.sh <scenario> [diskemu.vhd [generics]]"; exit 2; }
SCEN=$1; shift
cd "$(dirname "$0")/../.." || exit 1
ROOT=$(pwd)
DUT=rtl/disk/diskemu.vhd
[ -f $DUT ] || DUT=upstream/X68000_MiSTer/rtl/diskemu/diskemu.vhd
[ $# -ge 1 ] && { DUT=$1; shift; }
case $DUT in /*) ;; *) DUT=$ROOT/$DUT;; esac
W=build/sim/sasi/$SCEN
NVC=${NVC:-$(pwd)/tools/nvc/PFiles/NVC/bin/nvc.exe}; [ -x "$NVC" ] || NVC=nvc   # NVC, a local install, or nvc on the PATH
UP=$ROOT/upstream/X68000_MiSTer/rtl
S=$ROOT/sim/fdd
fail() { echo FAIL; exit 1; }
rm -rf "$W"
mkdir -p "$W"
cd "$W" || fail
DEPS="$S/sim_altram.vhd $UP/FDC/FDC_timing.vhd $UP/LIB/CRCGENN.vhd $UP/LIB/signext.vhd $UP/LIB/sftgen.vhd \
    $UP/FDC/fmmod.vhd $UP/FDC/mfmmod.vhd $UP/FDC/fmdem.vhd $UP/FDC/mfmdem.vhd \
    $UP/diskemu/wrotecont.vhd $UP/diskemu/sramcont.vhd $UP/diskemu/sasidev.vhd \
    $UP/diskemu/tracktable.vhd $UP/diskemu/mkgapsync.vhd $UP/diskemu/FDemu.vhd"
# VHDL-2008: upstream diskemu has expressions in port maps
"$NVC" --std=2008 --work=pocket:pocket -a --relaxed $DEPS "$DUT" > analyse.out 2>&1 || { tail -20 analyse.out; fail; }
"$NVC" --std=2008 --work=work:work -L . -a --relaxed $DEPS $UP/diskemu/diskemu.vhd $S/tb_sasi.vhd \
    >> analyse.out 2>&1 || { tail -20 analyse.out; fail; }
OUT=$("$NVC" --std=2008 -H 512m -L . --ieee-warnings=off --work=work:work -e --jit tb_sasi -gSCEN="$SCEN" "$@" \
    -r 2>&1)
echo "$OUT" > "$SCEN.out"
echo "$OUT" | grep -E '^(CHECK|checks|PASS|FAIL|  (image|data)|\*\* (Error|Fatal))'
echo "$OUT" | grep -q '^FAIL' && fail
echo "$OUT" | grep -q '^PASS' || fail
exit 0
