#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Mutation self-checks of the Task 11 benches (and 11b's sim/mem): each mutant is a one-line edit of a copy of the RTL under
# build/mut/<name>/, run through the committed bench, and must FAIL. Prints one line per mutant and exits 1 if any
# mutant passes. usage: sh sim/mutants.sh [dma_clocks]   (default 2000000 clocks per DMA mutant run)
cd "$(dirname "$0")/.." || exit 1
CLK=${1:-2000000}
bad=0
# mutate <src file> <dest dir> <old> <new>: exactly one occurrence of <old> (a Python regex) is replaced
mutate() {
    mkdir -p "$2" && python - "$1" "$2/$(basename "$1")" "$3" "$4" <<'EOF' || exit 1
import re, sys
src, dst, old, new = sys.argv[1:]
s = open(src, 'rb').read().decode('latin-1')
t, n = re.subn(old, new, s, count=1)
assert n == 1 and re.search(old, s), f"mutant pattern not found in {src}: {old}"
open(dst, 'wb').write(t.encode('latin-1'))
EOF
}
expect_fail() {  # <name> <command...>
    name=$1; shift
    if "$@" > "build/mut/$name.out" 2>&1; then echo "MUTANT PASSED (bench too weak): $name"; bad=1
    else echo "caught: $name"; fi
}
rm -rf build/mut
D=rtl/disk/diskemu.vhd
mutate $D build/mut/disk_busy "\tbusy<='0';" "\tbusy<='1';"
mutate $D build/mut/disk_cap5 "sasi5_cap\(31 downto 9\);" "sasi4_cap(31 downto 9);"
mutate $D build/mut/disk_wrreq "sasi_wrreq2<='1';" "sasi_rdreq2<='1';"
mutate $D build/mut/disk_magic 'if\(mist_buffdout/=x"31"\)' 'if(mist_buffdout/=x"32")'
for m in disk_busy disk_cap5 disk_wrreq disk_magic; do
    expect_fail $m sh -c "for s in sasi_read sasi_write sxsi_rw sram_ls; do sh sim/fdd/run_sasi.sh \$s build/mut/$m/diskemu.vhd || exit 1; done"
done
expect_fail disk_mut1 sh -c "for s in sasi_read sasi_write sxsi_rw sram_ls; do sh sim/fdd/run_sasi.sh \$s $D -gMUT=1 && exit 0; done; exit 1"
# DMA: a register that ignores ce. lm_as only matters when AS rises on a ce-low edge: run with the core's cadence.
mkdir -p build/mut/dma_lmas build/mut/dma_drqx
cp rtl/dma/dmach.vhd build/mut/dma_lmas/; cp rtl/dma/DMA63450.vhd build/mut/dma_drqx/
mutate rtl/dma/DMA63450.vhd build/mut/dma_lmas "(lm_as<='0';\r?\n\t*)elsif\(ce = '1'\)then" "\1else"
mutate rtl/dma/dmach.vhd build/mut/dma_drqx "(ldrqx:='0';\r?\n\t*)elsif\(ce = '1'\)then" "\1else"
expect_fail dma_lmas sh sim/dma/run.sh 1 $CLK 1 build/mut/dma_lmas
expect_fail dma_drqx sh sim/dma/run.sh 1 $CLK 0 build/mut/dma_drqx
# PSRAM1 read capture (sim/mem, Task 11b): the word taken a cycle early or late, and the chip clock at the old
# phase (clk inverted, 6.25 ns), which the fast corner's delays put past the window.
for m in mem_early mem_late; do mkdir -p build/mut/$m && cp rtl/mem/*.sv build/mut/$m/; done
mutate rtl/mem/cram_burst.sv build/mut/mem_early "if \(!b_we && t >= 8'\(LAT\) && t < last\)" "if (!b_we && t >= 8'(LAT - 1) && t < last - 1)"
mutate rtl/mem/cram_burst.sv build/mut/mem_late "if \(!b_we && t >= 8'\(LAT\) && t < last\)" "if (!b_we && t >= 8'(LAT + 1) && t <= last)"
expect_fail mem_early env MEM_RTL=build/mut/mem_early python sim/mem/run.py n40
expect_fail mem_late env MEM_RTL=build/mut/mem_late python sim/mem/run.py n40
expect_fail mem_phase env C1_PHASE_NS=6.25 python sim/mem/run.py n40f
# vidcont's line buffer write port cut (sim/video lockstep, Task 11b): a compositor input taken past the cut, and the
# address not delayed with the data.
for m in vid_grcolor vid_lbaddr; do mkdir -p build/mut/$m && cp rtl/video/*.vhd build/mut/$m/; done
mutate rtl/video/vidcont.vhd build/mut/vid_grcolor "gr_color => c_gr_color," "gr_color => gpalin_graph_eff,"
mutate rtl/video/vidcont.vhd build/mut/vid_lbaddr "lbaddr<=c_lbaddr;" "lbaddr<=hadly2;"
expect_fail vid_grcolor sh sim/video/run.sh vidcont 1 200000 build/mut/vid_grcolor
expect_fail vid_lbaddr sh sim/video/run.sh vidcont 1 200000 build/mut/vid_lbaddr
# vidcont's addry with its configuration term registered (Task 11b F17): the carry-in term dropped. Seed 2: seed 1's
# first 200k cycles never draw a mode with a carry-in.
mkdir -p build/mut/vid_ayci && cp rtl/video/*.vhd build/mut/vid_ayci/
mutate rtl/video/vidcont.vhd build/mut/vid_ayci "ay_bc <= ay_b \+ ay_ci;" "ay_bc <= ay_b;"
expect_fail vid_ayci sh sim/video/run.sh vidcont 2 200000 build/mut/vid_ayci
# vidcont's palette numbers one vid_ce late (Task 11b F18): the line buffer address, a compositor input and a black
# fallback term taken without the p_ stage (the last two caught by the mid-epoch config changes).
for m in pc_lbaddr pc_txten pc_fbmode; do mkdir -p build/mut/$m && cp rtl/video/*.vhd build/mut/$m/; done
mutate rtl/video/vidcont.vhd build/mut/pc_lbaddr "c_lbaddr <= p_hadly2;" "c_lbaddr <= hadly2;"
mutate rtl/video/vidcont.vhd build/mut/pc_txten "c_txten <= p_txten;" "c_txten <= txten;"
mutate rtl/video/vidcont.vhd build/mut/pc_fbmode "when p_gmode=\"00\" and p_memres='0'" "when gmode=\"00\" and p_memres='0'"
expect_fail pc_lbaddr sh sim/video/run.sh vidcont 2 200000 build/mut/pc_lbaddr
expect_fail pc_txten sh sim/video/run.sh vidcont 2 200000 build/mut/pc_txten
expect_fail pc_fbmode sh sim/video/run.sh vidcont 2 200000 build/mut/pc_fbmode
# PSRAM1 configuration (2026-11-22 hardware finding): without the synchronous pass, a chip another core left
# synchronous keeps that core's BCR (n40s starts the model so).
mkdir -p build/mut/mem_nosync && cp rtl/mem/*.sv build/mut/mem_nosync/
mutate rtl/mem/cram_burst.sv build/mut/mem_nosync "if \(cfg_b\) begin run <= 1; state <= S_SCFG; end" "if (cfg_b) begin run <= 1; ready <= 1; state <= S_IDLE; end"
expect_fail mem_nosync env MEM_RTL=build/mut/mem_nosync python sim/mem/run.py n40s
# PSRAM1 reads with UB#/LB# high (2026-11-22 hardware finding: the chip leaves DQ in high-Z and the pads keep the
# address phase's value; the model drives a byte not enabled as X)
mkdir -p build/mut/mem_ublb && cp rtl/mem/*.sv build/mut/mem_ublb/
mutate rtl/mem/cram_burst.sv build/mut/mem_ublb "\{cram_ub_n, cram_lb_n\} <= we \? 2'b11 : 2'b00;" "{cram_ub_n, cram_lb_n} <= 2'b11;"
expect_fail mem_ublb env MEM_RTL=build/mut/mem_ublb python sim/mem/run.py n40
# "Arcade fill" (2026-12-09): the box sent in the arcade mode, and the window in every mode.
for m in crop_box crop_win; do mkdir -p build/mut/$m && cp -r rtl/video build/mut/$m/video && cp -r rtl/pocket build/mut/$m/pocket; done
mutate rtl/video/mister_sync.sv build/mut/crop_box/video "assign VRTC_c = arcade \? VRTC : VRTC_b;" "assign VRTC_c = VRTC_b;"
mutate rtl/video/mister_sync.sv build/mut/crop_win/video "assign HRTC_c = arcade \? HRTC : HRTC_b;" "assign HRTC_c = HRTC;"
for m in crop_box crop_win; do expect_fail $m env CROP_V="$(pwd)/build/mut/$m/video" CROP_P="$(pwd)/build/mut/$m/pocket" CROP_WORK="$(pwd)/build/mut/$m/work" sh sim/video/run_crop.sh; done
# Turbo (2026-12-09): a pulse that never flips, no restart on a press, gating with the rate off, L read for R,
# MegaDrive 3's C left out, Capcom 6 gated. (The vblank edge is x68000_pocket.sv's; the bench feeds its own tick.)
T=rtl/pocket/x68_turbo.sv
mutate $T build/mut/turbo_noflip "pulse <= ~pulse;" "pulse <= pulse;"
mutate $T build/mut/turbo_norestart "if \(\|\(joy_i\[11:4\] & ~prev\)\) begin cnt <= 0; pulse <= 1'b1; end" "if (1'b0) begin end"
mutate $T build/mut/turbo_offgates "r != 2'd0 && " ""
mutate $T build/mut/turbo_lforr "set\[2\] \? joy_i\[11\] : joy_i\[10\]" "joy_i[10]"
mutate $T build/mut/turbo_md3c "16'h0230" "16'h0030"
mutate $T build/mut/turbo_cap6 "\(mode == 3'd5\)                 \? 16'h00C0 : 16'h0000" "(mode == 3'd5) ? 16'h00C0 : 16'h0030"
for m in turbo_noflip turbo_norestart turbo_offgates turbo_lforr turbo_md3c turbo_cap6; do
    expect_fail $m env ONLY=tb_turbo TURBO="$(pwd)/build/mut/$m/x68_turbo.sv" sh sim/pocket/run.sh
done
exit $bad
