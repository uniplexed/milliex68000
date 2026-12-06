# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.

# Clock constraints for the X68000 Pocket build. Replaces the core-template's apf_constraints.sdc and upstream's
# X68000.sdc (MiSTer clocks and pll names differ). Layout after NeoMillie's synth/neogeo/pocket.sdc.

create_clock -name clk_74a -period 13.468 [get_ports clk_74a]
create_clock -name clk_74b -period 13.468 [get_ports clk_74b]
create_clock -name bridge_spiclk -period 13.468 [get_ports bridge_spiclk]

# The video PLL is reprogrammed at run time; derive_pll_clocks sees only its power-up integer M (no K) and models
# 74.25 MHz. Constrain its output at the fastest family instead, 75.249 MHz (family 3, x68k_video_words.svh).
# Defined before derive_pll_clocks, which leaves a pin that already has a clock alone.
create_clock -name clk_scan -period 13.289 [get_pins -compatibility_mode {*|video_clock|pll_inst|*counter[0].output_counter|divclk}]

derive_pll_clocks
derive_clock_uncertainty

# PLL outputs (rtl/pocket/pll_core_0002.v, rtl/pocket/pll_native.v):
#   core   pll_core altera_pll_i: [0] 80 MHz ramclk = vidclk, [1] 40 MHz sysclk, [2] 40 MHz +90 (APF video bus),
#          [3] 80 MHz +8594 ps (PSRAM1's chip clock, cram_burst's chipclk)
#   sdram  pll_core altera_pll_sd_i: [0] 96.525 MHz sdclk (its own PLL: no single PLL gives all three in range)
#   video  x68k_video_clock's pll_native: scanclk, reprogrammed per CRTC mode
set clk_ram [get_clocks {*|pll|pll_inst|altera_pll_i|*[0]*divclk}]
set clk_sys [get_clocks {*|pll|pll_inst|altera_pll_i|*[1]*divclk}]
set clk_sd  [get_clocks {*|pll|pll_inst|altera_pll_sd_i|*[0]*divclk}]

# upstream X68000.sdc: the four 80 <-> 40 MHz multicycles between the core PLL's two outputs (a 40 MHz register
# launches or captures on every other 80 MHz edge, 25 ns rather than 12.5 ns between them)
set_multicycle_path -from $clk_ram -to $clk_sys -start -setup 2
set_multicycle_path -from $clk_ram -to $clk_sys -start -hold 1
set_multicycle_path -from $clk_sys -to $clk_ram -end -setup 2
set_multicycle_path -from $clk_sys -to $clk_ram -end -hold 1

# upstream X68000.sdc: the line buffers' port B is read-only (upstream's second form, *~PORT_B_WRITE_ENABLE_REG,
# matches nothing in Quartus 25.1)
set_false_path -from {*~portb_we_reg} -to {*VLBUF*}

# upstream X68000.sdc's sprite BG VRAM multicycle, narrowed to the write side: paths launched by the 40 MHz sysclk
# into bgvh/bgvl (sprram.vhd: write port on sclk, write enable bgv_wr and sys_ce, one sysclk in four). Upstream's
# form (-to bgvram:* alone) also relaxed the read port, whose address registers run on vclk = 80 MHz and take
# spritec's bg_addr, which can change every 80 MHz clock (bg_x in bg_BUSY): that path stays single-cycle here.
# Paths from the 80 MHz clock into the write port keep upstream's 80 -> 40 MHz multicycle above.
set_multicycle_path -from $clk_sys -to [get_registers {*|X68K_top|spmem|bgv*}] -setup 2
set_multicycle_path -from $clk_sys -to [get_registers {*|X68K_top|spmem|bgv*}] -hold 1

# Not taken from upstream: the MPU and DMA multicycles (Task 10 Step 4: none unless STA fails on them and an
# assertion backs the exception), the false path from contcont's contval registers (contcont is still in the core;
# not copied: needs the same evidence as Step 4), and those on memcont, cachecont and em3802 (blocks not in this core).

# SDRAM (gv_sdram's sdram_fp, NeoMillie's sdram_ctrl pins and timing). dram_clk is sdclk inverted by the DDIO output
# cell (the SDRAM samples on the falling edge of the controller clock).
# Delay values from the datasheet of the Pocket's AS4C32M16MSA-6BIN as NeoMillie took them (x32 sibling
# AS4C16M32MSA-6BIN, same family and speed grade, AC characteristics pages 17-18):
#  - input max 5.9 = tAC(3) 5.5 ns (CL3, 1.8 V) + 0.4 ns board flight;
#  - input min 2.5 = tOH 2.5 ns, board flight conservatively taken as 0;
#  - output max 2.0 = tCMS/tCAS/tCDS (command, address, data setup) 2.0 ns;
#  - output min -1.0 = -tCMH/tCAH/tCDH (hold) 1.0 ns.
create_generated_clock -name dram_clk -invert \
    -source [get_pins -compatibility_mode {*|pll|pll_inst|altera_pll_sd_i|*[0]*divclk}] \
    [get_ports dram_clk]

set_input_delay  -clock dram_clk -max 5.9 [get_ports {dram_dq[*]}]
set_input_delay  -clock dram_clk -min 2.5 [get_ports {dram_dq[*]}]

set_output_delay -clock dram_clk -max  2.0 [get_ports {dram_a[*] dram_ba[*] dram_dqm[*] dram_dq[*] dram_ras_n dram_cas_n dram_we_n dram_cke}]
set_output_delay -clock dram_clk -min -1.0 [get_ports {dram_a[*] dram_ba[*] dram_dqm[*] dram_dq[*] dram_ras_n dram_cas_n dram_we_n dram_cke}]

# CL3 read data: READ registered at sdclk edge t, the SDRAM (inverted clock) sees it at t+0.5T, drives the data
# tAC after its edge t+2.5T and the controller captures it at t+4T, 1.5 clocks after the launching dram_clk edge
# (the single-cycle default is 0.5T). No -hold exception: the next word launches T/2 before this capture, so the
# default hold check against it is a real constraint.
set_multicycle_path -setup -end 2 -from [get_clocks dram_clk] -to $clk_sd

# PSRAM0 (main RAM, NeoMillie's cram_ctrl, asynchronous: no clock on its pins). These are windows on the
# register-to-pad delay the clock counts assume, in the frame of the 80 MHz clock (T = 12.5 ns), NeoMillie's values:
#  - outputs reach the pad no earlier than 3.0 ns and no later than T - 1.5 - uncertainty (about 10.87 ns);
#  - inputs need the pad at most T - 8.5 = 4.0 ns before the sampling edge; input hold -min 3.0 (the chip drives
#    until OE#/CE#, launched on the sampling edge, reach it).
# RD_WAIT budget (x68_pocket_mem: RD_WAIT 7 = 87.5 ns): 10.87 + 4.0 + 0.8 assumed flight = 15.67 ns on top of tAA 70,
# 85.67 ns, 1.83 ns spare. WR_WAIT 5 (6 clocks, 75 ns) covers tCW 70 ns plus 2 ns of pad skew.
set cram0_out [get_ports {cram0_a[*] cram0_dq[*] cram0_adv_n cram0_ce?_n cram0_oe_n cram0_we_n cram0_ub_n cram0_lb_n}]
set cram0_in  [get_ports {cram0_dq[*]}]
set_output_delay -clock $clk_ram -max  1.5 $cram0_out
set_output_delay -clock $clk_ram -min -3.0 $cram0_out
set_input_delay  -clock $clk_ram -max  8.5 $cram0_in
set_input_delay  -clock $clk_ram -min  3.0 $cram0_in

# PSRAM1 (TVRAM, cram_burst, synchronous burst at 80 MHz). cram1_clk is the core PLL's [3] (80 MHz, 8594 ps after
# [0]) through a DDIO output cell, as openfpga-PlayStation's FULL_RATE chip clock: every pin launched on a rising edge
# of [0] reaches the chip 8.6 ns before its rising edge and 3.9 ns after it. Values: AS1C8M16PL datasheet rev 1
# Aug 2018 as sim/mem/cellularram_burst_model.sv takes them, board flight taken as 0:
#  - outputs: setup 3.0 ns (tSP; CE# tCSP 4.0 ns), hold 2.0 ns (tHD);
#  - inputs: valid tACLK 9.0 ns after the chip edge, held tKOH 2.0 ns after the next one. cram_burst takes the word
#    off the pad (rdata, an input register on [0]) at the second rising edge of [0] after the chip edge,
#    25 - 8.6 = 16.4 ns after it; the default relationship is the first such edge, hence the setup
#    multicycle of 2. No -hold exception: the default hold check (that first edge against this word, i.e. the next
#    word against its own capture edge) is the real constraint.
# WAIT is not monitored (cram_burst keeps every burst inside one row).
create_generated_clock -name cram1_clk -source [get_pins -compatibility_mode {*|pll|pll_inst|altera_pll_i|*[3]*divclk}] \
    [get_ports cram1_clk]
set cram1_out [get_ports {cram1_a[*] cram1_dq[*] cram1_adv_n cram1_cre cram1_oe_n cram1_we_n cram1_ub_n cram1_lb_n}]
set cram1_ce  [get_ports {cram1_ce?_n}]
set_output_delay -clock cram1_clk -max  3.0 $cram1_out
set_output_delay -clock cram1_clk -min -2.0 $cram1_out
set_output_delay -clock cram1_clk -max  4.0 $cram1_ce
set_output_delay -clock cram1_clk -min -2.0 $cram1_ce
set_input_delay  -clock cram1_clk -max  9.0 [get_ports {cram1_dq[*]}]
set_input_delay  -clock cram1_clk -min  2.0 [get_ports {cram1_dq[*]}]
set_multicycle_path -setup -end 2 -from [get_clocks cram1_clk] -to $clk_ram
set_false_path -from [get_ports {cram0_wait cram1_wait}]

# The APF clocks, the 74.25 MHz reference and the three PLLs are asynchronous to each other. The core PLL's 80 and
# 40 MHz come from one VCO and stay related (one group); every crossing between groups is a synchronizer or a
# handshake (x68_apf, x68_media, gv_sdram's gray pointers and toggles, x68_video_out). Defined last, after every
# generated clock (dram_clk and cram1_clk must exist when the groups are set).
set_clock_groups -asynchronous \
    -group { bridge_spiclk } \
    -group { clk_74a } \
    -group { clk_74b } \
    -group [get_clocks {*|pll|pll_inst|altera_pll_i|*divclk cram1_clk}] \
    -group [get_clocks {*|pll|pll_inst|altera_pll_sd_i|*divclk dram_clk}] \
    -group [get_clocks {clk_scan}]
