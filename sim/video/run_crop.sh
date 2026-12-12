#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# "Arcade fill" bench (tb_crop.sv, Icarus Verilog): what reaches the APF bus per mode.
# usage: sh sim/video/run_crop.sh     CROP_V=<dir> / CROP_P=<dir>: other copies of rtl/video / rtl/pocket (mutants)
# Prints PASS and exits 0, or FAIL and exits 1.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
BIN=${IVERILOG_BIN:-$ROOT/../neomillie/tools/oss-cad-suite/bin}
[ -x "$BIN/iverilog" ] || [ -x "$BIN/iverilog.exe" ] || BIN=$(dirname "$(command -v iverilog)")   # else Icarus on the PATH
PATH="$BIN/../lib:$BIN:$PATH"
UP=$ROOT/upstream/X68000_MiSTer/rtl/VIDEO
V=${CROP_V:-$ROOT/rtl/video}
P=${CROP_P:-$ROOT/rtl/pocket}
WORK=${CROP_WORK:-$ROOT/build/sim/crop}
mkdir -p "$WORK" && cd "$WORK" || exit 1
ok=1
case_run() {  # <name> <parameters...>
    n=$1; shift
    A=""; for p in "$@"; do A="$A -Ptb_crop.$p"; done
    "$BIN/iverilog" -g2012 -o "$n.vvp" -s tb_crop $A "$V/mister_sync.sv" "$V/x68k_native_crtc.sv" \
        "$UP/x68k_video_window.sv" "$UP/x68k_video_cdc.sv" "$P/x68_video_out.sv" "$ROOT/sim/video/tb_crop.sv" > "$n.log" 2>&1 \
        && "$BIN/vvp" -n "$n.vvp" >> "$n.log" 2>&1
    grep -q '^TEST PASSED' "$n.log" && ! grep -q FAIL "$n.log" && r=PASS || r=FAIL
    echo "$n: $r $(grep -m2 -E 'FAIL|error' "$n.log" | tr '\n' ' ')"
}
{
# Street Fighter II' as measured: filled, and the box with "Native"
case_run sf2_fill                                     W=384 H=224 SLOT=3 &
case_run sf2_native   FILL=0                          W=512 H=256 SLOT=2 &
# one step off the arcade mode in each respect: the box goes out
case_run narrow       HE=60                           W=512 H=256 SLOT=2 &
case_run wide         HE=62                           W=512 H=256 SLOT=2 &
case_run short        VE=251                          W=512 H=256 SLOT=2 &
case_run tall         VE=253                          W=512 H=256 SLOT=2 &
case_run interlaced   VM=1                            W=512 H=256 SLOT=2 &
case_run dots256      MODE=0 HTOTAL=75 HB=13 HE=61    W=384 H=256 SLOT=1 &
case_run khz31        LINES=568 HTOTAL=98 MODE=5 FAM=3 HF=1 HB=28 HE=76 VB=40 VE=264 W=512 H=512 SLOT=6 &
# other modes keep their slots with "Arcade fill"
case_run ipl768       LINES=568 HTOTAL=137 MODE=6 FAM=0 HF=1 HB=28 HE=124 VB=40 VE=552 W=768 H=512 SLOT=7 &
case_run chase        LINES=257 HTOTAL=37 MODE=0 HB=0 HE=32 VB=16 VE=240              W=256 H=256 SLOT=0 &
wait
} > results.txt
cat results.txt
grep -q FAIL results.txt && ok=0
[ "$(grep -c ': PASS' results.txt)" = 11 ] || ok=0
[ $ok = 1 ] && { echo PASS; exit 0; }
echo FAIL; exit 1
