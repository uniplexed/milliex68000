#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Pocket layer benches (Icarus Verilog): block device, video bridge fallback (debug), keyboard path, PLL writer.
# usage: sh sim/pocket/run.sh   (ONLY=<bench> runs one bench; TURBO=<file> swaps in another x68_turbo.sv)
# Prints PASS and exits 0 only if all the benches print TEST PASSED and tools/pll_calc.py passes, else FAIL.
# Icarus comes from OSS CAD Suite; set IVERILOG_BIN to its bin directory if it is not at the default.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
BIN=${IVERILOG_BIN:-$ROOT/../neomillie/tools/oss-cad-suite/bin}
[ -x "$BIN/iverilog" ] || [ -x "$BIN/iverilog.exe" ] || BIN=$(dirname "$(command -v iverilog)")   # else Icarus on the PATH
PATH="$BIN/../lib:$BIN:$PATH"
UP=$ROOT/upstream/X68000_MiSTer/sys/pll_cfg
P=$ROOT/rtl/pocket
[ -x "$BIN/iverilog" ] || [ -x "$BIN/iverilog.exe" ] || { echo "Icarus not found in $BIN: set IVERILOG_BIN to the bin directory of an OSS CAD Suite"; echo FAIL; exit 1; }
mkdir -p "$ROOT/build/sim/pocket" && cd "$ROOT/build/sim/pocket" || exit 1
ok=1
run() {  # run <top> <files...>
    top=$1; shift
    [ -n "$ONLY" ] && [ "$ONLY" != "$top" ] && return
    "$BIN/iverilog" -g2012 -I "$P" -o "$top.vvp" -s "$top" "$@" || { ok=0; return; }
    # osk_font.hex and friends resolve against the working directory
    out=$("$BIN/vvp" "$top.vvp" $PLUS 2>&1); printf '%s
' "$out" | tail -n "${TAIL:-12}"
    printf '%s
' "$out" | grep -q '^TEST PASSED' && ! printf '%s
' "$out" | grep -q 'FAIL' || ok=0
}
S=$ROOT/sim/pocket
run tb_media "$S/tb_media.sv" "$P/x68_media.sv"
run tb_video_out "$S/tb_video_out.sv" "$P/x68_video_out.sv"
run tb_video_rate "$S/tb_video_rate.sv" "$P/x68_video_out.sv"
run tb_input "$S/tb_input.sv" "$P/x68_input.sv" "$P/x68_osk.sv" "$ROOT/rtl/apf/common.v"
run tb_bridge_wd -DSIM_PORT "$S/tb_bridge_wd.sv" "$S/sim_mf_datatable.v" "$ROOT/rtl/apf/core_bridge_cmd.v" "$ROOT/rtl/apf/common.v"
run tb_apf "$S/tb_apf.sv" "$P/x68_apf.sv"
run tb_turbo "$S/tb_turbo.sv" "${TURBO:-$P/x68_turbo.sv}"
run tb_sram_slot "$S/tb_sram_slot.sv" "$P/x68_sram_slot.sv"
run tb_disk_swap "$S/tb_disk_swap.sv" "$P/x68_disk_swap.sv"
# FULL=1: the swap at full scale (40 MHz, 10 ms tick), sf2 and garou, for the 1 s / 5 s / 0.1 s boundaries (slow)
[ -n "$FULL" ] && { PLUS=+full; run tb_disk_swap -DTICKV=400000 "$S/tb_disk_swap.sv" "$P/x68_disk_swap.sv"; PLUS=; }
run tb_pll_cfg "$S/tb_pll_cfg.sv" "$P/pll_cfg_min.sv" "$UP/altera_pll_reconfig_top.v" "$UP/altera_pll_reconfig_core.v"
# x68_media writes the save slot's size at a fixed data table entry: slot 5's position in data.json
python "$ROOT/tools/check_save_slot.py" || ok=0
# the PLL files synth/x68000 compiles: video words within 1 ppm of upstream, VCOs, pll_core frequencies
out=$(python "$ROOT/tools/pll_calc.py") || ok=0; printf '%s
' "$out" | tail -n 18
[ $ok -eq 1 ] && { echo PASS; exit 0; }
echo FAIL; exit 1
