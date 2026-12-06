#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The fast-mode stretch bench (tb_stretch.sv, Icarus Verilog): rtl/video's x68k_native_crtc + mister_sync per case,
# and upstream's for the cases that must be identical to it (same signature).
# usage: sh sim/video/run_stretch.sh [MUT]   MUT=1 builds the copy with -DSTRETCH_MUT (limit check removed).
# Prints PASS and exits 0, or FAIL and exits 1.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
BIN=${IVERILOG_BIN:-$ROOT/../neomillie/tools/oss-cad-suite/bin}
[ -x "$BIN/iverilog" ] || [ -x "$BIN/iverilog.exe" ] || BIN=$(dirname "$(command -v iverilog)")   # else Icarus on the PATH
PATH="$BIN/../lib:$BIN:$PATH"
UP=$ROOT/upstream/X68000_MiSTer/rtl/VIDEO
V=${STRETCH_RTL:-$ROOT/rtl/video}   # STRETCH_RTL: another copy (mutation checks)
W=$ROOT/build/sim/stretch
mkdir -p "$W" && cd "$W" || exit 1
COMMON="$UP/x68k_video_window.sv $UP/x68k_video_cdc.sv"
MUTDEF=; [ "$1" = 1 ] && MUTDEF=-DSTRETCH_MUT
ok=1
# case <name> <side: new|up> <parameters...>
case_run() {
    n=$1; side=$2; shift 2
    P=""; for p in "$@"; do P="$P -Ptb_stretch.$p"; done
    if [ $side = up ]; then F="-DUPSTREAM $UP/mister_sync.sv $UP/x68k_native_crtc.sv"; else F="$MUTDEF $V/mister_sync.sv $V/x68k_native_crtc.sv"; fi
    "$BIN/iverilog" -g2012 -o "$n.vvp" -s tb_stretch $P $F $COMMON "$ROOT/sim/video/tb_stretch.sv" > "$n.log" 2>&1 \
        && "$BIN/vvp" -n "$n.vvp" >> "$n.log" 2>&1
    grep -q '^TEST PASSED' "$n.log" && ! grep -q FAIL "$n.log" && r=PASS || { r=FAIL; ok=0; }
    echo "$n: $r $(grep -o 'signature [0-9a-f]\{16\}' "$n.log") $(grep -m2 FAIL "$n.log" | tr '\n' ' ')"
}
L=2432   # one 15 kHz line in scan clocks: (0x4B + 1) x 8 dots x divisor 4
{
case_run off_sf2      new LINES=260 FMIN=632320 FMAX=632320 &
case_run off_chasehq  new LINES=257 FMIN=625024 FMAX=625024 &
case_run off_heavynova new LINES=244 BOX=243 FMIN=593408 FMAX=593408 &
case_run on_sf2       new LINES=260 STRETCH=1 FMIN=632320 FMAX=632320 &
case_run on_chasehq   new LINES=257 STRETCH=1 BOX=256 FMIN=626832 FMAX=$((626832 + L)) &
case_run on_heavynova new LINES=244 STRETCH=1 BOX=256 FMIN=626832 FMAX=$((626832 + L)) &
# Chase H.Q. with the registers read on hardware (G3/G4 2026-12-05: R00 0x25, R02 0, R03 0x20, R06 16, R07 240, 256 dots)
case_run on_chase_hw  new LINES=257 HTOTAL=37 MODE=0 HB=0 HE=32 VB=16 VE=240 STRETCH=1 BOX=256 WIN=224 FMIN=626832 FMAX=$((626832 + L)) &
# zeroed CRTC registers (before the IPL sets them): the box stays shut (upstream gives no VS here to compare)
case_run on_zero      new LINES=1 HTOTAL=0 MODE=0 HB=0 HE=0 VB=0 VE=0 STRETCH=1 BOX=0 FMIN=1 FMAX=2000000 &

case_run on_fam3      new LINES=568 HTOTAL=98 MODE=5 FAM=3 HF=1 STRETCH=1 FMIN=1349568 FMAX=1349568 &
case_run reset_mid    new LINES=244 STRETCH=1 RESETMID=1 FMIN=626832 FMAX=$((626832 + L)) &
case_run toggle       new LINES=244 STRETCH=1 TOGGLE=1 FRAMES=12 FMIN=593408 FMAX=$((626832 + L)) &
case_run up_sf2       up  LINES=260 FMIN=632320 FMAX=632320 &
case_run up_chasehq   up  LINES=257 FMIN=625024 FMAX=625024 &
case_run up_heavynova up  LINES=244 BOX=243 FMIN=593408 FMAX=593408 &
case_run up_fam3      up  LINES=568 HTOTAL=98 MODE=5 FAM=3 HF=1 FMIN=1349568 FMAX=1349568 &
# interlace: VS to VS alternates by half a line, so only the signature against upstream is checked
case_run on_lace15    new LINES=260 VM=1 STRETCH=1 FMIN=1 FMAX=2000000 &
case_run up_lace15    up  LINES=260 VM=1 FMIN=1 FMAX=2000000 &
case_run on_lace31    new LINES=568 HTOTAL=98 MODE=5 FAM=3 HF=1 VM=3 STRETCH=1 FMIN=1 FMAX=2000000 &
case_run up_lace31    up  LINES=568 HTOTAL=98 MODE=5 FAM=3 HF=1 VM=3 FMIN=1 FMAX=2000000 &
wait
} > results.txt
cat results.txt
grep -q FAIL results.txt && ok=0
s() { grep "^$1:" results.txt | grep -o 'signature [0-9a-f]\{16\}'; }
for p in "off_sf2 up_sf2" "on_sf2 up_sf2" "off_chasehq up_chasehq" "off_heavynova up_heavynova" "on_fam3 up_fam3" "on_lace15 up_lace15" "on_lace31 up_lace31"; do
    set -- $p
    [ -n "$(s $1)" ] && [ "$(s $1)" = "$(s $2)" ] && echo "same as upstream: $1" || { echo "FAIL signature $1 vs $2"; ok=0; }
done
[ $ok = 1 ] && { echo PASS; exit 0; }
echo FAIL; exit 1
