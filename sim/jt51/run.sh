#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Lockstep bench: pristine upstream jt51 (renamed ref_*) against build/jt51 (run tools/jt51_patch.py first).
# usage: run.sh <clocks> <seed>. Prints PASS and exits 0 on zero mismatches, else FAIL and exits 1.
[ $# -eq 2 ] || { echo "usage: run.sh <clocks> <seed>"; exit 2; }
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
B=${OSS_CAD:-$ROOT/../neomillie/tools/oss-cad-suite}   # an OSS CAD Suite, else Icarus on the PATH
[ -d "$B" ] && export PATH="$B/bin:$B/lib:$PATH"
W=$ROOT/build/sim_jt51
SRC=$ROOT/upstream/X68000_MiSTer/rtl/sound/jt51
fail() { echo FAIL; exit 1; }
mkdir -p "$W/ref"
[ -f "$W/ref/ref_jt51.v" ] || for f in "$SRC"/*.v; do sed 's/\bjt51/ref_jt51/g' "$f" > "$W/ref/ref_$(basename "$f")"; done
iverilog -g2005 -o "$W/tb_$2.vvp" -s tb "$ROOT/sim/jt51/tb_lockstep.v" "$W"/ref/*.v "$ROOT"/build/jt51/*.v || fail
OUT=$(vvp -n "$W/tb_$2.vvp" +clocks=$1 +seed=$2 2>&1) || { echo "$OUT"; fail; }
echo "$OUT"
echo "$OUT" | grep -q ' mismatches=0$' && echo PASS || fail
