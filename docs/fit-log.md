# Fit log

This file records every integrated fit of the core: date, commit, ALMs, M10K, DSP, slack per clock, and a per-entity table.

## Fits

### 2026-11-21, Task 10 (clocks), first integrated fit attempt: does not fit

Working tree on fd019d8/4e8d873 plus the Task 10 clock changes; Quartus 25.1std Lite, `--parallel=1`, 5CEBA4F23C8.
The fitter stops at placement: 1,930 LABs needed against 1,848 (Error 170012).

| Measure | Value | Budget |
|---|---|---|
| ALMs needed | 19,241 / 18,480 (104%) | 16,600 |
| ALMs in final placement | 19,064 | |
| M10K | 153 / 308 | 292 |
| Block memory bits | 867,169 | |
| DSP | 9 | |
| Registers | 15,603 | |
| Pins | 224 / 224 | |
| Fractional PLLs | 3 / 4 | |

Largest blocks (fitter, ALMs): X68K_top 16,725; fx68k 2,589; diskemu (SASI/SxSI/SRAM) 2,472; fdu 2,132; DMA63450
2,113; x68_pocket_mem 1,422; vidcont 1,210; jt51 772; x68k_native_crtc 594; x68_input 561; MFP 555; x68_media 490.
No slack per clock: STA needs a fit. Post-map STA (estimated delays) is under "Clocks" below.
tools/check_map.py on this map report: 64 checks, 0 failures.

### 2026-11-21, Task 11 (the gate): measurement fits, the Step 4 levers, the device fit

Quartus 25.1std Lite, default parallelism. Task 10's device fit stopped before placement, so its report has no
resource-by-entity table. The per-entity numbers below come from measurement fits of the same revision on
5CEBA5F23C8 (same family, package and speed grade, 29,080 ALMs), set only in scratch copies of the revision
(`synth/x68000_a5`, not committed: `DEVICE 5CEBA5F23C8`, and the 16 PSRAM1 location assignments that the A5's F23
package does not allow dropped, so the fitter places those pins itself). "ALMs needed" is the fitter's packing figure,
the same measure as the device's. Every fit: tools/check_map.py 0 failures (64 checks before the strip, 59 after:
the D88 state machines are gone); tools/fit_floor.py PASS on every fit (from F2 on with diskemu's floor taken
from the stripped file's own standalone fit: F2's 1,221 is under 60% of upstream's residual, by design).

| Fit | Device | Commit / tree | ALMs needed | M10K | Registers | DSP | PLLs |
|---|---|---|---|---|---|---|---|
| F1 base | 5CEBA5 | dac2885's RTL (Task 10 tree) | 19,428 | 151 | 17,029 | 9 | 3 |
| F2 lever 1, D88 strip | 5CEBA5 | + rtl/disk/diskemu.vhd | 17,895 (-1,533) | 145 | 16,539 | 9 | 3 |
| F3 lever 2, report 2.3 cap + slba | 5CEBA5 | + cap, slba in rtl/disk | 17,757 (-138) | 145 | 16,372 | 9 | 3 |
| F5 device | **5CEBA4F23C8** | the F3 tree, pocket.sdc of dac2885 | **17,644 / 18,480 (95%)** | 145 / 308 | 16,192 | 9 | 3 / 4 |
| F6 diagnostic | 5CEBA5 | F3, the measurement projects' settings | 17,111 | 145 | 16,039 | 9 | 3 |
| F7 diagnostic | 5CEBA5 | F3, MUX_RESTRUCTURE ON | 15,881 | 145 | 16,135 | 9 | 3 |
| F8 diagnostic | 5CEBA4F23C8 | F5, MUX_RESTRUCTURE ON | 15,661 / 18,480 (85%) | 145 / 308 | 16,336 | 9 | 3 / 4 |

Per entity, F1 and F3 against each block's own measured size, with F7 (F3 built with MUX_RESTRUCTURE ON). Standalone: the block alone on the Pocket device with
the measurement projects' settings (report sections 2.3 and 2.4, synth/disk_proto, synth/pocket_layer). MiSTer: the
same upstream block in the full MiSTer fit (report 2.2, build/x68000_mister). ALMs needed.

| Entity | F1 | F3 | F7 (MUX ON) | Standalone | MiSTer | F3 against its reference |
|---|---|---|---|---|---|---|
| DMA63450 (shared engine) | 2,220 | 2,284 | 2,110 | 2,056 | 4,332 | +228 (+11%) |
| fx68k (upstream, unchanged) | 2,608 | 2,621 | 1,959 |  | 1,929 | **+692 (+36%)** |
| fdu (unified floppy) | 2,144 | 2,116 | 1,881 | 2,076 |  | +40 |
| x68_pocket_mem | 1,504 | 1,512 | 1,357 | 1,991 (about 450 of it virtual pins) |  | about -30 |
| diskemu (SASI, SxSI, SRAM) | 2,684 | 1,035 | 842 | 2,164 upstream residual, 1,168 the F3 file | 2,491 (with D88) | -133 against 1,168 |
| vidcont (report 2.3 savings) | 1,258 | 1,198 | 1,215 |  | 1,387 | -189 |
| jt51 (patched) | 730 | 719 | 682 | 767 | 1,084 | -48 |
| X68K_top own logic (glue, IO decode) | 1,132 | 1,140 | 1,177 |  | 1,338 | -198 |
| MFP (upstream) | 597 | 590 | 541 |  | 477 | +113 |
| vcreg (upstream) | 305 | 303 | 276 |  | 136 | **+167** |
| x68k_native_crtc (upstream) | 374 | 369 | 368 |  | 378 | -9 |
| X68mmapCV (upstream) | 223 | 219 | 173 |  | 195 | +24 |
| spritec (report 2.3 savings) | 197 | 200 | 194 |  | 204 | -4 |
| sprregs (upstream) | 188 | 169 | 131 |  | 93 | **+76** |
| scc (upstream) | 194 | 199 | 181 |  | 167 | +32 |
| rp5c15 (counter for divider) | 163 | 156 | 177 |  | 262 | -106 |
| e6258 ADPCM (upstream) | 148 | 151 | 122 |  | 125 | +26 |
| sramram (M10K, byte-enable glue) | 142 | 144 | 96 |  | 96 | +48 |
| other upstream blocks under 100 each | about 330 | about 340 | about 270 |  | about 290 | about +50 |
| x68000_pocket own logic (clock enables, status, glue) | 362 | 358 | 337 | not measured |  | new |
| x68_media | 476 | 481 | 452 | 396 |  | +85 |
| x68_input (with PS/2, OSK control) | 497 | 485 | 453 | 513 |  | -28 |
| core_bridge_cmd | 216 | 225 | 172 | 191 |  | +34 |
| x68_osk_overlay | 125 | 122 | 122 | 125 |  | -3 |
| x68k_video_clock (pll_cfg_min + PLL) | 129 | 130 | 134 | 107 |  | +23 |
| XE1AP (joystick protocol, upstream) | 85 | 83 | 73 | not measured |  | new |
| audio_i2s, x68_video_out, x68_apf | 176 | 174 | 155 | 128 (no x68_apf) |  | +46 |
| io_bridge_peripheral, io_pad_controller (APF) | 187 | 194 | 176 | 175 |  | +19 |
| **Total (apf_top)** | **19,428** | **17,757** | **15,881** |  |  |  |

Where the ALMs went (F3, against the plan's block sum of report section 3):
- Blocks nobody had measured: x68000_pocket's own logic 358 and XE1AP 83, about 440 together.
- Upstream blocks that are unchanged but larger than in the MiSTer fit: fx68k +692, vcreg +167, MFP +113, sprregs +76,
  sramram +48, scc +32, e6258 +26, X68mmapCV +24, about +1,180 together. Their RTL is the same file; what differs is
  the build. Every standalone measurement used `OPTIMIZATION_MODE "AGGRESSIVE PERFORMANCE"` and Quartus defaults;
  the core builds with the core-template settings of `synth/pocket_common.qsf` on top (SAFE_STATE_MACHINE,
  PRE_MAPPING_RESYNTHESIS, OPTIMIZATION_TECHNIQUE SPEED, MUX_RESTRUCTURE OFF, the four PHYSICAL_SYNTHESIS options,
  WYSIWYG remap, router logic duplication). Fits F6 to F8 below measure that: the cause is MUX_RESTRUCTURE OFF.
- Rewritten blocks grew a little in context (DMA +228, x68_media +85, fdu +40) and the rest landed at or under their
  standalone size; nothing synthesis trimmed (tools/fit_floor.py PASS on every fit).
- The residual diskemu was the largest single excess: 2,684 integrated against 2,164 standalone, almost all of it
  dead D88 logic that Quartus kept (lever 1 below).

#### Lever 1: the dead D88 code out of the residual diskemu (Step 4.1)

rtl/disk/diskemu.vhd, a POCKET copy of upstream's diskemu.vhd. Under X68K_top's ties (slots 1..0 unmounted, drive
and FD-emulator ports idle, fec_fdsync "00") upstream's D88 path cannot run, but Quartus keeps its state machines
(fdstate, sbufstate, fbufstate, wrotecont, FDemu's mkgapsync were all in Task 10's map report). Deleted: the D88
parser and track builder, its write-back, the track table, the sector and track buffers, CRC, FDemu and wrotecont;
busy, mist_rd/wr(1..0) and the drive outputs are tied to what upstream holds under those ties, the FD-emulator
outputs (open in X68K_top) to 0. The entity is unchanged, so X68K_top is untouched; synth/x68000_core.qsf lists the
copy and drops wrotecont, tracktable, mkgapsync, fecbuf, FDemu and the four FDC modulator files only FDemu used.

Estimate in the plan: -300 to -500 ALMs. Measured: F1 to F2, **-1,533 ALMs** (diskemu 2,684 to 1,221), 6 M10K fewer,
quartus_map ALUTs of diskemu 4,764 to 2,239.

Equivalence: `sh sim/fdd/run_sasi.sh <scenario>`, new (no bench covered the SASI side): upstream's diskemu (library
work) and the core's (library pocket) in lockstep on one stimulus, wired as X68K_top wires DISKE_D88, each with its
own model of x68_media's sector handshake (x68_media.sv's read and write timing) and of the sramram block. Every
clock, every output X68K_top connects is compared (SASI bus, SRAM ports, mist_lba/rd/wr/buffdin, busy, initdone).
Scenarios:
- `sasi_read` (the brief's): SASI Read(6) of block 0 returns the image's first 256 bytes, status 00, message 00;
  Read(6) of blocks 3-4 (across an image block) and of the last block 63. 1,098 checks, 38,492 lockstep clocks.
- `sasi_write`: Write(6) of blocks 5-6, read back, a read elsewhere forcing the write-back, Test Unit Ready; the image
  changes in exactly those 512 bytes. 1,373 checks, 55,644 clocks.
- `sxsi_rw`: SxSI IDs 2-5 (slots 4-7, four capacities): Read(6) of LBA 0 with diskemu's X68SCSI1 header patch at
  0x0A-0x0D, Read Capacity(10), Write(10) of LBA 3-4, Read(10) back, write-back, image check. 12,959 checks, 443,644
  clocks.
- `sram_ls`: SRAM load (32 sectors), every CPU word read back, 256 words written by the CPU, store, image check, no
  further transfer. 10 checks (8,192 + 256 words and 2 images inside them), 196,320 clocks.
All four pass with upstream's diskemu on both sides (before the strip), with the strip, and with lever 2. The bench
fails as it should: `-gMUT=1` (the media model serves the next block) fails every scenario; four one-line mutants of
rtl/disk/diskemu.vhd (busy tied 1, SxSI ID 5's capacity decrement, SASI write request as read, one byte of the
X68SCSI1 magic) each fail at least one scenario, through the lockstep or the data checks.

Upstream race found (not masked, not changed): a SASI read command whose first request reaches diskemu while the sync
write-back that ended the previous command is still running sees sectbusy low for one sys_ce (es_sasi drops
sasi_bufbusy on sasidone while the new read is pending) and returns the buffer's stale byte 0 as the first data byte.
The bench waits out the write-back before reading back (`settle` in tb_sasi.vhd); the lockstep shows the core does
exactly what upstream does. A 68000 driver that issues the next command within the write-back (an SD write through
the APF bridge, hundreds of microseconds) would see it. To report upstream, and an M2 question.

#### Lever 2: report section 2.3's remaining mechanical savings (Step 4.2)

Section 2.3's list, against the core as built: DMA, memory system, XDF controller, video and RTC savings are in
(or superseded by the 2.4 rewrites), the PLL writer is in, jt51's patches are in. Left: the D88 engine's four
variants. Two of them (shared image-address adder, track-builder counters) were D88 code and went with lever 1. The
other two are on the SASI side and are now in rtl/disk/diskemu.vhd: `cap` (SxSI capacity: one decrement after the
mux instead of four before it) and `slba` (each target's lba_sasiN was a second register always loaded with
cur_slbaN's value; now cur_slbaN and a valid bit give the same output, 0 before the first load).

Measured: F2 to F3, **-138 ALMs** (diskemu 1,221 to 1,035; registers -167). Same four scenarios pass, lockstep
against upstream.

Standalone size of the F3 diskemu (for tools/fit_floor.py's floor, which used upstream's 2,164):
synth/disk_proto/p_res_strip (w_res with rtl/disk/diskemu.vhd, 5CEBA4F23C8): 1,168.0 ALMs, 5 M10K.

#### Step 4.3: stop

Nothing else of section 2.3 is left. The levers measured in the report stop here.

#### F5: the device fit (`python tools/build.py x68000`)

The F3 tree on the Pocket's 5CEBA4F23C8, synth/x68000 as committed plus this task's RTL and file-list changes,
pocket.sdc as of dac2885 (Task 10's fix round: the bgvram multicycle on its write side only). The fitter completes:

| Measure | Value | Budget |
|---|---|---|
| ALMs needed | **17,644 / 18,480 (95%)** | 16,600: **over by 1,044** |
| LABs | 1,833 / 1,848 (99%) | |
| M10K | 145 / 308 | 292 |
| Block memory bits | 852,065 | |
| DSP | 9 / 66 | |
| Registers | 16,192 | |
| Pins | 224 / 224 | |
| Fractional PLLs | 3 / 4 | |

tools/check_map.py: 59 checks, 0 failures. tools/fit_floor.py: PASS (DMA63450 2,208, x68_pocket_mem 1,493,
jt51 718, fx68k 2,610, vidcont 1,178, fdu 2,123, diskemu 1,036, x68_media 477, x68_input 482; floors as in the
tool, diskemu's from synth/disk_proto/p_res_strip). The entity table matches F3 within about 1-2% per block.

STA (quartus_sta, the build's own run, fitted netlist, authoritative). Worst slack per clock in ns, setup / hold:

| Clock | Slow 85C | Slow 0C | Fast 85C | Fast 0C |
|---|---|---|---|---|
| 80 MHz clk_ram | **-3.290** / 0.418 (TNS -50.463) | **-3.413** / 0.406 | 0.053 / 0.181 | 0.224 / 0.139 |
| 40 MHz clk_sys | 3.257 / 0.293 | 3.380 / 0.267 | 14.871 / 0.137 | 16.081 / 0.093 |
| 96.525 MHz clk_sd | 1.163 / 0.427 | 1.222 / 0.409 | 5.213 / 0.170 | 5.670 / 0.155 |
| dram_clk | 1.916 / 3.909 | 1.884 / 3.975 | 2.423 / 4.170 | 2.436 / 4.178 |
| cram1_clk | 1.514 / 3.623 | 1.580 / 3.593 | 1.789 / 4.050 | 1.784 / 4.067 |
| clk_scan | 5.483 / 0.530 | 5.300 / 0.510 | 9.681 / 0.181 | 10.028 / 0.173 |
| clk_74a | 5.263 / 0.431 | 5.070 / 0.413 | 9.616 / 0.177 | 10.001 / 0.166 |
| bridge_spiclk | 9.524 / 0.593 | 9.747 / 0.580 | 11.581 / 0.197 | 11.787 / 0.188 |

Multicorner worst: setup -3.413, hold 0.093, recovery 8.123, removal 0.516, minimum pulse width 0.781. Every hold,
recovery and removal check meets.

Task 10 Step 4, first run (no MPU or DMA exception; pocket.sdc has none): every path from or to fx68k and DMA63450
meets at 40 MHz, slow 85C. Worst from the 68000 +6.571 (busControl rLDS to vcreg's read mux), to the 68000 +7.126
(abus to dataIo dbin), from the DMA +4.015 (dack0 to vcreg's read mux), to the DMA +4.133 (abus to a channel's
register mux). The post-map estimates of Task 10 (-16.92 / -10.46 ns) were placement-free and did not hold.
Second run (assertion-backed exceptions only): **not needed and not made**; no MPU or DMA path fails, so no exception
is added. The assertion that would back a DMA-to-DMA multicycle now exists (sim/dma/tb_lockstep.vhd, below).

The 80 MHz failures are not Task 10 Step 4's paths. Top five at slow 85C (Step 5):
1. -3.290: cram1_dq[11] (and the other 15 data pins, -3.29 to about -2.6) into cram_burst's dq_n capture registers,
   PSRAM1 burst read data. The capture register already sits in the DDIO input cell. Clock path out to the chip
   12.02 ns from the launch edge (global clock 5.25, DDIO out 2.07, pad 2.23), then tACLK 9.0 ns (sdc input delay),
   then 2.76 ns pad to register: the word arrives about 15.8 ns after the chip edge that the falling-edge capture
   register expects it within 12.5. This is the PSRAM1 burst design's I/O budget at 80 MHz (Task 4's tv_burst/
   cram_burst, constrained by Task 10), not placement.
2. -0.310: cram_ctrl dq_in[1] to dq_out[9] (PSRAM0 read data into the write data register, 80 MHz).
3. -0.130: vidcont vaddr[1] to gv_sdram caddrh[2][8].
4. -0.113: x68k_native_crtc field_sync[1] to gv_sdram caddrh[3][15].
5. -0.063: vidcont g0_voffset_lat[3] to gv_sdram caddrh[3][15].
Everything after the first group is within 0.32 ns.

DMA-to-DMA multicycle ground, added (for later, unused now): sim/dma/tb_lockstep.vhd has a third instance of
rtl/dma, clocked only on the edges where the DUT's ce (or reset) acts and fed the inputs held from the falling edge
before; its outputs must equal the DUT's at every rising edge, so no register of rtl/dma moves without ce outside
reset. In the core, DMA63450 runs on sysclk with ce = sys_ce, one sysclk in four in both CPU speeds
(x68000_pocket.sv `sys_ce <= &div_sys`). Run: seeds 1-8 x 7,000,000 clocks, 0 mismatches, 5,606,834 edges with ce
low among the 56,000,000 checked. Mutant (dmach's DRQ sampler updated on every clock): caught at cycle 16,054.
Fix round 1 (review): that run's ce was low only about 10% of the time and at random, while sys_ce is low 3 clocks
in 4, so one case was barely reached: the CPU's AS rising on a ce-low edge and still high at the next ce edge with a
channel pending (DMA63450's lm_as must hold across the ce-low edges for buschkv(4) to fire). A mutant with lm_as
loaded on every clock passed. The bench now has `CEMODE` (sim/dma/run.sh's third argument): 1 is ce one clock in
four, as the core; and bus_cycle releases AS at a random phase of ce and idles up to 6 clocks with AS high. A
counter reports that case. `sh sim/dma/run.sh <seed> 7000000 1`, seeds 1-8: PASS, 0 mismatches, ce low on
5,249,3xx of 7,000,0xx edges each, 207,062 to 209,420 AS rises on ce-low edges held to the next ce edge per seed
(180,043 to 184,833 of them with DRQ up). Mode 0 rerun with the new AS stimulus, seeds 1-8 x 7,000,000: PASS, 37,347
to 41,848 such cases per seed. The lm_as mutant now fails in both modes (cycle 6,457 in mode 1, 16,121 in mode 0);
`sh sim/mutants.sh` runs it and the DRQ-sampler mutant, plus the four diskemu mutants and tb_sasi's -gMUT=1.

Step 5 (timing fails on paths other than Task 10 Step 4's): OPTIMIZATION_MODE and three fitter seeds, each a full
compile of the F5 tree on 5CEBA4F23C8 in a scratch revision (synth/x68000_t*, not committed):

| Run | ALMs needed | 80 MHz setup, slow 85C (TNS) | slow 0C | 96.5 MHz | Top path |
|---|---|---|---|---|---|
| F5, SEED 1, AGGRESSIVE PERFORMANCE | 17,644 | -3.290 (-50.463) | -3.413 | 1.163 | cram1_dq into cram_burst dq_n |
| SEED 2 | 17,639 | -3.287 (-51.045) | -3.400 | 1.263 | same |
| SEED 3 | 17,677 | -3.287 (-52.088) | -3.400 | 1.164 | same |
| SEED 4 | 17,690 | -3.298 (-54.587) | -3.420 | 1.137 | same |
| OPTIMIZATION_MODE "HIGH PERFORMANCE EFFORT" | 17,644 | -3.290 (-50.463) | -3.413 | 1.163 | same (the same figures as F5) |

SEED 3's first two quartus_map runs stopped with an internal error (OPT, opt_op_add.cpp line 10225), the second
with --parallel=1; it was run again later and completed. The PSRAM1 capture path does not move with placement: its
budget is the pads, the chip's tACLK and the clock's round trip. Stopped here, as the brief says. Fixing it is a
change to the PSRAM1 burst read path (capture on a later edge or a shifted clock, as a working Pocket core with
burst PSRAM does), which belongs to the memory system's owner, not to a fit task.

#### Diagnostics: where the upstream blocks' growth comes from (measurement only, nothing committed)

The unchanged upstream blocks are larger here than in MiSTer's fit of the same RTL with the same Quartus 25.1
(fx68k 2,621 against 1,929). Two scratch fits on 5CEBA5F23C8, the F3 tree:

| Fit | Settings | ALMs needed | fx68k | 80 MHz setup (TNS) | 40 MHz | 96.5 MHz |
|---|---|---|---|---|---|---|
| F3 | pocket_common.qsf as committed | 17,757 | 2,621 | -3.957 (-73.990) | 4.413 | 0.782 |
| F6 | the measurement projects' settings: pocket_common without SAFE_STATE_MACHINE, PRE_MAPPING_RESYNTHESIS, OPTIMIZATION_TECHNIQUE SPEED, MUX_RESTRUCTURE OFF, WYSIWYG remap, the four PHYSICAL_SYNTHESIS options, ROUTER_LCELL_INSERTION, ECO_OPTIMIZE_TIMING | 17,111 (-646) | 2,676 | -3.818 (-62.298) | 2.918 | 0.840 |
| F7 | pocket_common with **MUX_RESTRUCTURE ON** (MiSTer's value; the template has OFF), nothing else changed | **15,881 (-1,876)** | **1,959** | -3.863 (**-179.737**) | 4.499 | 1.473 |

MUX_RESTRUCTURE OFF is the cause: with ON, quartus_map's ALUTs drop 27,753 to 23,615 and fx68k lands where MiSTer
has it (map ALUTs 2,896 against MiSTer's 2,870). F7's per-entity: fx68k 1,959, DMA63450 2,110, fdu 1,881,
x68_pocket_mem 1,357, vidcont 1,215, diskemu 842, jt51 682, MFP 541, vcreg 276, sprregs 131; fit_floor PASS.
The cost is timing at 80 MHz: besides the PSRAM1 capture (-3.86), internal 80 MHz paths now fail by up to 2.2 ns
(cram_ctrl dq_in to dq_out -2.214, the graphics palette RAM grpal into the line-buffer write data -2.178), TNS
-73.99 to -179.74. F8, the same on the device (synth/x68000_tmux: synth/x68000 plus `MUX_RESTRUCTURE ON`, the F5 tree, pocket.sdc of
dac2885): **15,661 / 18,480 ALMs (85%), 939 under the 16,600 budget**, 1,788 / 1,848 LABs, 145 M10K, 16,336
registers; fit_floor PASS, check_map 0 failures. STA slow 85C setup: 80 MHz **-3.299** (TNS -78.473; slow 0C -3.432),
40 MHz +4.117, 96.5 MHz +1.163, every other clock positive; every hold check met (worst fast 0C 0.100). 80 MHz paths:
the same PSRAM1 capture (-3.299), then vidcont vaddr into gv_sdram's v_tag and caddrh (-0.574, -0.525). 68000 and DMA
paths: worst +4.226 (to the DMA), +4.409 (from it), +4.687 (from the 68000), +7.788 (to it), no exception.
Not applied to the committed build at the time: it is a project setting outside report section 2.3, so it is the
owner's call (Task 11 report, next levers). Applied in Task 11b on the owner's decision (2026-11-21), fit F11 below.

#### Task 11b: PSRAM1 capture on a shifted chip clock, MUX_RESTRUCTURE ON (F11)

Changes: PSRAM1's chip clock is no longer the 80 MHz clock inverted but pll_core outclk_4, 80 MHz +8594 ps (44 steps
of the 640 MHz VCO's 195.3 ps), through the DDIO, as openfpga-PlayStation's FULL_RATE mode drives the same chips;
cram_burst takes each read word straight off the pad into rdata (FAST_INPUT_REGISTER) on the second rising edge of
the 80 MHz clock after the chip edge (pocket.sdc: setup multicycle 2 from cram1_clk, default hold), and keeps CE#/OE#
low one clock longer on reads so the last word is still driven at its capture (the port timing is unchanged: a read
skips S_GAP). pocket_common.qsf: MUX_RESTRUCTURE ON. The sim/mem pin model now drops read data to X as soon as CE# or
OE# rise and past a row end, the DDIO stub registers its inputs as the cell does, X reads as random values
(`--x-assign unique`), and the bench adds the fitted pin delays at the slow 85C or (suffix f) the fast 0C corner.

F11 (synth/x68000, this tree, quartus_map with --parallel=1 for the OPT internal error seen in SEED 3):
**15,803 / 18,480 ALMs (86%), 797 under the 16,600 budget**, 1,796 / 1,848 LABs, 16,386 registers, 145 M10K,
9 DSP, 3 / 4 PLLs; fit_floor PASS (DMA63450 2,019, fx68k 1,977, fdu 1,889, x68_pocket_mem 1,373, vidcont 1,197,
diskemu 850, jt51 684), check_map 59 checks 0 failures, pll_calc PASS (outclk 3 at 44.001 VCO steps).

STA: the PSRAM1 read capture is met at every corner: setup +0.380 ns (slow 85C, cram1_dq[10]: chip clock to pin
12.024 ns, tACLK 9.0, pin to rdata 2.967, against the capture clock's 7.687 at rdata), hold +0.314 ns (fast 0C,
cram1_dq[12]). PSRAM1 outputs: setup +2.404, hold +1.881. 40 MHz +3.665, 96.5 MHz +0.645, every hold check met
(worst fast 0C +0.063, 40 MHz). **Not met: 80 MHz internal paths, -0.760 ns (TNS -15.046) at slow 85C, -0.666 at
slow 0C, met at the fast corners.** The failing paths are the two F8 named: vidcont `vaddr[4..5]` into gv_sdram's
`v_tag[0..1][*]` (-0.760 to -0.495), and cram_ctrl `dq_in` into `dq_out` (-0.558). No 68000 or DMA path fails.

sim/mem on this tree (n260, t260, n40, t40, t80, each at both corners): PASS, 0 data errors, 0 missed deadlines.
The bench's pin delays (slow C1_CLK 3.857, C1_IN 2.760; fast 1.598, 1.069) were taken from an earlier fit of this
work; F11's worst pins are within 0.21 ns of them (slow C1_IN 2.967), inside the STA's 0.380 / 0.314 ns margins.
Mutants (sim/mutants.sh): the word taken a clock early, a clock late, and the chip clock back at the old phase
(6.25 ns, fast corner) all FAIL the bench.

#### Task 11b: the two internal 80 MHz paths of F11 (F12)

- gv_sdram: the clear inputs (g_caddr, g_clear) are registered before the clear pick. vidcont's g<n>_caddr is an
  adder off its line counter, and the pick compared it against caddrh, chose the page and compared that against
  all eight stream tags in one clock (F11 -0.760). The clear now reaches the SDRAM side one 80 MHz clock (12.5 ns)
  later. Not observable by X68000 software: the clear request already crosses into sdclk through a 3-flop
  synchronizer, and a fill of the same row that gets ahead of it is invalidated by the pick (v_tag to 1ff) and
  refetched after the clear, as a fill overtaken by a CPU write is (inv_row). vidcont does not read page 0 while it
  clears it, so that case does not arise there either.
- x68_pocket_mem: cram0's wdata is m_wdata_r alone instead of `m_busy ? m_wdata_r : ram_wdat`. cram_ctrl reads
  wdata only at E3 of a write, where m_busy has been set since the take that latched m_wdata_r, so the mux always
  chose m_wdata_r there: identical behaviour, and ram_wdat (X68K_top's data bus, which carries cram0's own read
  data) no longer reaches dq_out (F11 -0.558).

F12 (synth/x68000, this tree; the first quartus_map stopped on the OPT internal error, the retry completed):
**15,616 / 18,480 ALMs (85%), 984 under budget**, 1,785 / 1,848 LABs, 16,067 registers, 145 M10K; fit_floor PASS,
check_map 59 checks 0 failures. 80 MHz setup -0.186 (TNS -0.205) at slow 85C, **-0.318 (TNS -1.046) at slow 0C**,
met at the fast corners; both F11 path groups are gone. 40 MHz +3.370, 96.5 MHz +1.100, PSRAM1 outputs +2.405,
worst hold +0.041 (80 MHz, fast 0C). What remains is M10K to M10K through the video path, all upstream's logic
past gv_sdram: the line-cache RAMs' read port (CACHEMEMWN, g_rdat, unregistered) into grpal's palette RAM address
(-0.318), and grpal's RAM output into the line-buffer write data LBUFWD_Q (-0.201).

sim/mem on F12's tree: the 10 configurations PASS (0 data errors, 0 missed deadlines, 0 late clears), and the three
PSRAM1 capture mutants are caught. Two exploratory mutants survive, and that is expected: removing the pick's
invalidation of cached rows (the bench, like vidcont, never clears a row a stream is about to show again), and
feeding cram0 ram_wdat again (the bench holds the write data for the whole request, as the contract asks). Neither
was added to sim/mutants.sh. A first run of this round, with the clear registers declared but never loaded,
failed every configuration (n40: 12,355 data errors, stale page 0 rows after clears): the bench does see
a clear that is lost.

#### Task 11b: the video M10K paths, closed (F14)

F12's remaining failures are reads of M10K blocks: the line caches' read port (CACHEMEMWN) through vidcont's
nibble pick into the graphic palette RAM's address, and grpal's read port through the palette mix, vidcont's black
fallback and the compositor into LBUFWD_Q. In Cyclone V the read port's write-enable register (portb_we_reg,
PORT_B_WRITE_ENABLE_REG) is the launch point of every read out of the block: these are real read paths. Upstream's
`set_false_path -from {*~portb_we_reg} -to {*VLBUF*}` (kept in pocket.sdc) hides nothing that fails: with it
removed, the paths into VLBUF have +0.177 ns or more (F12 knob tree, slow 0C).

Measured on F12's tree, nothing committed until the last step:

| Fit | Change | ALMs | 80 MHz worst setup (TNS), slow 0C |
|---|---|---|---|
| F12 seeds 2-5 | SEED 2..5 | 15,599-15,630 | -0.232 / -0.395 / -0.610 / -0.538 |
| k1 | ROUTER_TIMING_OPTIMIZATION_LEVEL MAXIMUM | 15,616 | -0.318 (identical to F12: OPTIMIZATION_MODE "AGGRESSIVE PERFORMANCE" in x68000_core.qsf already sets it, and PLACEMENT_EFFORT_MULTIPLIER 4.0, per the fit report's settings table) |
| k2 | k1 + PLACEMENT_EFFORT_MULTIPLIER 4.0, FINAL_PLACEMENT_OPTIMIZATION ALWAYS | 15,616 | -0.318 (identical) |
| k3 | FITTER_EFFORT "STANDARD FIT", PHYSICAL_SYNTHESIS_EFFORT EXTRA | 15,550 | -0.153 (-0.223), grpal into LBUFWD_Q only |
| k4 | k2 + k3 | 15,550 | -0.153 (identical to k3) |
| k3 seeds 2-5 | | 15,585-15,629 | -0.704 / -0.123 / -0.574 / -0.384 |
| F13 (+ seeds 2-5) | k3 and a second register stage on X68K_top's line buffer write port (address, data, enables), for register retiming to move back into the compositor | 15,641 | -0.576 (-1.367); seeds -0.700 / -0.493 / -0.535 / -0.236. Retiming did not use it; reverted |

F14 (committed): k3's two settings in x68000_core.qsf (pocket_common.qsf keeps the template's AUTO FIT for the other
projects), and vidcont's line buffer write port one vid_ce late, cut at the compositor's inputs: every actual of
vc_compositor_normal (priorities, enables, exon, hp, bp, gg, gt, ah, sprite and text codes and colours, the graphic
colour after the black fallback, gcode1, the rank-2 and first-trigger flags, the even and odd2 palette words), the
legacy mix, lvviden, lhviden, lbaddr and lbwr are registered on vid_ce, and lbwdat is the compositor of those
registers. The line buffer gets the same word at the same address of the same buffer one 80 MHz clock later
(vid_ce is 1 in X68K_top); the render side writes the buffer the scan side is not reading, and the swap is a line
away (x68k_native_crtc: the scan side switches at its line event, the render side 3+ clocks after, so upstream
already writes a few clocks past the scan side's switch). Not observable by X68000 software.

F14 (synth/x68000): **15,487 / 18,480 ALMs (84%), 1,113 under budget**, 1,777 / 1,848 LABs, 15,759 registers,
146 M10K (one more than F12; not traced), 9 DSP, 3 PLLs; fit_floor PASS, check_map 59 checks 0 failures, pll_calc
PASS. **STA: every clock met at every corner.** Worst setup +0.354 ns (the PSRAM1 read capture, cram1_dq[10], slow
0C), worst hold +0.084; 80 MHz internal paths, 40 MHz +4.154, 96.5 MHz +1.182, PSRAM1 outputs +2.405 / hold +1.875,
the PSRAM1 capture's hold +0.314 (fast 0C).

Seeds 2-5 of F14's tree: +0.399, +0.384, +0.682, and **-0.242 (SEED 5)**. SEED 5 fails only the PSRAM1 read capture
(10 paths, cram1_dq into rdata): the fitter put the chip clock's PLL output counter where its clock path is 0.61 ns
longer (counter 1.881 against 1.661 ns, counter to clock buffer 1.261 against 0.839 ns); the pad and input register
delays are the same. The capture window is about 0.67 ns wide at C8 (F14: setup +0.354, hold +0.314), so the
committed build meets it but a placement change can lose it. Open: pin the core PLL's output counters (a location
assignment from F14's placement) or re-centre the phase per build; not done here.

Verification of the cut: the vidcont lockstep against upstream compares lbaddr, lbwdat and lbwr with upstream's
values one vid_ce earlier (gen_lockstep.py 'delayed'), every other output as before; 8 seeds x 50M cycles, 2.15e9
checks each, 0 mismatches. sim/mutants.sh adds two mutants, both caught at 200k cycles: a compositor input taken
past the cut (gr_color, 12,964 mismatches) and the address not delayed with the data (173,067 mismatches). The whole suite: 12 mutants, 12 caught.

#### Task 11b: the PSRAM1 capture's clocks pinned (F15)

Where the clocks went (fit reports, PLL Usage Summary and Info 11162): the core PLL is always FRACTIONALPLL_X54_Y1
(clk_74a reaches only the two bottom fractional PLLs; the SDRAM PLL is X0_Y1). What moves is the output counter
(PLLOUTPUTCOUNTER_X54_Y0..Y8) and the global buffer (CLKCTRL_G0..G15) of each output. Capture clock general[0] /
chip clock general[3]: F14 Y3 G10 / Y2 G11; seed 2 Y3 G10 / Y1 G9; seed 3 Y2 G10 / Y0 G9; seed 4 Y7 G4 / Y3 G10;
seed 5 Y0 G10 / Y6 G7. Counters Y0..Y3 time alike, Y6..Y8 about 0.23 ns slower in the cell and 0.42 ns to the buffer
(slow 85C); the fitter also sets the input delay chains per pin.

x68000_core.qsf pins F14's pair (owner's choice): general[0] on PLLOUTPUTCOUNTER_X54_Y3_N1 and CLKCTRL_G10,
general[3] on PLLOUTPUTCOUNTER_X54_Y2_N1 and CLKCTRL_G11. F15, the committed tree with SEED 1..5
(synth/x68000_f15s1..5, scratch projects sourcing x68000_core.qsf): every assignment honoured, every seed meets
every clock at every corner.

| SEED | ALMs | worst setup / hold | PSRAM1 capture setup (slow 85C / 0C) | hold (fast 85C / 0C) | 80 MHz | 40 MHz | 96.5 MHz |
|---|---|---|---|---|---|---|---|
| 1 | 15,493 | +0.165 / +0.100 | +0.367 / +0.354 | +0.466 / +0.312 | +0.165 | +4.613 | +0.786 |
| 2 | 15,509 | +0.366 / +0.030 | +0.380 / +0.366 | +0.468 / +0.314 | +0.366 | +4.728 | +0.922 |
| 3 | 15,507 | +0.366 / +0.110 | +0.380 / +0.366 | +0.468 / +0.314 | +0.366 | +5.033 | +1.133 |
| 4 | 15,484 | +0.021 / +0.022 | +0.387 / +0.389 | +0.458 / +0.311 | +0.021 | +4.702 | +0.271 |
| 5 | 15,480 | +0.379 / +0.082 | +0.387 / +0.379 | +0.463 / +0.312 | +0.379 | +3.864 | +1.163 |

The PSRAM1 capture is now the same in every seed (setup +0.354 to +0.389, hold +0.311 to +0.314). The 80 MHz worst
path is no longer the capture in seeds 1 and 4: sprregs vdisp_vid into spritec's select-list RAM write enable
(+0.165, +0.021), met but thin in seed 4. The window is still about 0.67 ns wide and centred: pinning makes it
repeatable, not wider. A review of the five fits' clock paths found seed 4's pairing (capture clock on a far counter)
gives a 1.046 ns window biased to setup (+0.682 / +0.364), which board flight time would eat into; F16 measures it.

#### Task 11b: SEED 4's clock pairing pinned (F16, committed)

x68000_core.qsf now pins general[0] (80 MHz, captures rdata) on PLLOUTPUTCOUNTER_X54_Y7_N1 / CLKCTRL_G4, general[1]
(40 MHz) on X54_Y6_N1 / CLKCTRL_G5 so the 80/40 MHz skew stays fixed, and general[3] (PSRAM1's chip clock) on
X54_Y3_N1 / CLKCTRL_G10. The far counter's extra clock latency grows at the slow corner (+0.43 ns there, +0.08 ns
fast), as the chip's round trip does, so it widens the window and biases it to setup, the side unknown board flight
time takes. F16, SEED 1..5 (synth/x68000_f16s1..5, the same assignments): every assignment honoured.

| SEED | ALMs | worst setup / hold | PSRAM1 capture setup (slow 85C / 0C) | hold (fast 85C / 0C) | PSRAM1 out | 40 MHz | 96.5 MHz |
|---|---|---|---|---|---|---|---|
| 1 | 15,508 | +0.444 / +0.083 | +0.682 / +0.765 | +0.529 / +0.364 | +2.368 / +2.062 | +4.491 / +0.120 | +0.860 |
| 2 | 15,495 | **-0.194** / +0.047 | +0.682 / +0.765 | +0.529 / +0.364 | +2.346 / +2.071 | +3.940 / +0.096 | +0.693 |
| 3 | 15,499 | +0.063 / +0.126 | +0.682 / +0.765 | +0.529 / +0.364 | +2.367 / +2.063 | +4.345 / +0.126 | +1.040 |
| 4 | 15,493 | +0.638 / +0.040 | +0.682 / +0.765 | +0.529 / +0.364 | +2.349 / +2.070 | +4.246 / +0.124 | +1.188 |
| 5 | 15,481 | +0.315 / +0.027 | +0.682 / +0.765 | +0.529 / +0.364 | +2.368 / +2.062 | +4.864 / +0.114 | +0.805 |

The PSRAM1 capture is the same in every seed: window 1.046 ns (setup +0.682, hold +0.364) against F15's 0.668,
the outputs and the 40 MHz hold are met. The default seed (the committed build) meets every clock with +0.444 ns,
against F15's +0.165. SEED 2 fails, and not on the capture: sprregs vdisp_vid into spritec's select-list RAM write
enable, -0.194 ns (9 paths), the same 80 MHz path that F15 SEED 4 met by only +0.021 and SEED 3 here by +0.063. It
is placement-sensitive with either pairing. Open: that sprite path is the next one to make robust (the select list
RAM's write enable from the vertical display registers); until then a build that changes placement must check it.

sim/mem's PSRAM1 pin delays retaken from F16 SEED 1 (C1_CLK: clock to pin less the capture clock's latency at rdata
after common clock pessimism removal; C1_IN: pin to rdata): slow 85C 3.517 / 3.034 ns (cram1_dq[12], setup), fast
0C 1.191 / 1.209 ns (cram1_dq[3], hold). With them, sim/mem's 10 configurations PASS (0 data errors, 0 missed deadlines,
0 late clears) and sim/mutants.sh catches 12 of 12, the PSRAM1 capture mutants among them.

#### Task 11b: the sprite line number's configuration term registered (F17)

The F16 SEED 2 failure: sprregs vdisp_vid (sprite VDISP, already in the video clock) through vidcont's
spr_y_adj (vvbgn - VDISP, halved when double scanned), the line-number adder (addry) and spritec's sprite Y range
compare into its select-list RAM's write enable. vidcont now sums ay_b + ay_ci, the part of addry that depends only
on configuration inputs (vvbgn, sp_vdisp and the mode bits hres, vres, vd1, hfreq, sp_vres, sp_lh), into a
register on vid_ce; addry = ay_a + that register, ay_a (the raster line) unchanged. Modulo 2**10 the sum is the
same.

Accepted difference (not a datasheet ruling, a timing one): after a write to one of those configuration registers,
addry takes the new value one vid_ce (12.5 ns) later than upstream's; on every other cycle it is identical.
spritec reads linenum (= addry) from the clock after hcomp on (the BG line address, then sprite selection and
render), so only a write landing in the clock before one of those reads could change what that line shows. The value already crosses from the 40 MHz system clock
through sprregs' and the CRTC registers' synchronisers; one more 80 MHz clock is within the timing an X68000 program
can place a 68000 write at (a bus cycle is 100 ns at 10 MHz). Coverage: the vidcont lockstep compares addry in every
cycle whose configuration inputs equal those of the last ce cycle (gen_lockstep.py 'quasi'), and counts the others
as skipped (4.4M to 5.8M of 50M cycles per seed, the chaos epochs where configuration changes every cycle).

F17 (the F16 tree plus this change), SEED 1..5 (synth/x68000_f17s1..5):

| SEED | ALMs | 80 MHz setup / hold | PSRAM1 capture setup / hold | PSRAM1 out | 40 MHz | 96.5 MHz |
|---|---|---|---|---|---|---|
| 1 | 15,603 | +0.483 / +0.021 | +0.682 / +0.364 | +2.349 / +2.070 | +4.290 / +0.112 | +1.163 |
| 2 | 15,599 | +0.285 / +0.044 | +0.682 / +0.364 | +2.348 / +2.070 | +4.366 / +0.119 | +0.747 |
| 3 | 15,618 | +0.086 / +0.100 | +0.682 / +0.364 | +2.349 / +2.070 | +4.199 / +0.105 | +0.861 |
| 4 | 15,618 | +0.001 / +0.136 | +0.682 / +0.364 | +2.367 / +2.063 | +4.734 / +0.047 | +1.014 |
| 5 | 15,618 | **-0.134** / +0.115 | +0.682 / +0.364 | +2.368 / +2.062 | +4.473 / +0.095 | +1.179 |

The sprite path no longer appears in any seed's worst paths. SEED 5 fails, and SEED 4 is at +0.001, on the path
F12 left open: a line cache read (CACHEMEMWN, gv_sdram) through vidcont's nibble pick, g4_valid and the palette
number mux into grpal's palette RAM address (M10K to M10K, about 3 ns of block clock-to-out); SEED 3's worst is the
compositor after the F14 cut (+0.086 .. +0.25). Open: that line cache to palette address path is the next to make
robust; a cut there moves the palette reads, so every compositor input and the video lockstep's palette model
would have to follow by one clock.

Verification: vidcont lockstep 8 seeds x 50M cycles, about 2.14e9 checks each, 0 mismatches; spritec and
compositor lockstep 2M cycles, 0 mismatches (RTL unchanged, benches regenerated); sim/mutants.sh 13 of 13 caught,
with vid_ayci (the carry-in term dropped; seed 2, as seed 1's first 200k cycles never draw a mode with a carry-in).

#### Task 11b: the palette numbers one vid_ce late (F18)

The F17 SEED 5 failure: a line cache read (CACHEMEMWN) through vidcont's nibble pick, g4_valid and the palette
number mux into grpal's palette RAM address. With ref_compositor (the core's setting) vidcont now registers its six
palette numbers (tpalno, spalno, gpal0no, gpal1no, gpal0no2, gpal1no2) on vid_ce, so the palette RAMs' data arrives
one vid_ce later, and every other term that meets that data before the F14 cut's c_ registers is taken one vid_ce
later with it from a p_ stage: the compositor's non-palette inputs (priorities, enables, exon, hp, bp, gg, gt, ah,
sprite and text codes, gcode1, the rank-2 and first-trigger flags), the black fallback's terms (gmode, memres, exon,
hp, the two non-zero flags), text palette 0, the video enables, lbaddr and lbwr. The line buffer gets the same words
at the same addresses one more 80 MHz clock later (two after upstream). Without ref_compositor (the legacy mix)
nothing is delayed.

Accepted difference (timing): a CPU write to a palette (graphic, text or sprite palette RAM) is seen by one more
pixel than in upstream, because the pixel's palette read happens one 80 MHz clock (12.5 ns) later relative to the
write; a write to text palette 0 or to a mode register is taken with the pixel as before (both through the p_
stage). A 68000 bus cycle is 100 ns at 10 MHz and the write crosses the 40 MHz system clock first.

Bench changes (sim/video/gen_lockstep.py), all for vidcont:
- 'own' memories: each instance gets its own palette data, a hash of the palette number it presented in the last
  cycle with ce high (the M10K address register; vid_ce is 1 in the core). Before, both instances read a
  combinational hash of upstream's number.
- 'delayed' takes a depth: the palette numbers are compared one ce late, lbaddr, lbwdat and lbwr two.
- Palette contents change at an epoch's start (the hash salt); the instance one ce behind meets the new contents one
  ce earlier in its pipeline, the accepted difference above. The delayed outputs are not compared for their depth
  + 1 ce after an epoch starts; those compares are counted (16k to 19k of about 2.1e9 per seed).
- Configuration inputs are also re-drawn in one cycle in 5000 of the normal epochs, with the raster running. Without
  it the bench could not see a compositor or fallback term taken without the p_ stage (both mutants passed).

F18 (the F17 tree plus this change), SEED 1..5 (synth/x68000_f18s1..5): **every seed meets every clock at every
corner.**

| SEED | ALMs | 80 MHz setup / hold | PSRAM1 out | 40 MHz | 96.5 MHz |
|---|---|---|---|---|---|
| 1 | 15,349 | +0.662 / +0.139 | +2.349 / +2.070 | +5.711 / +0.044 | +1.163 |
| 2 | 15,378 | +0.682 / +0.077 | +2.348 / +2.070 | +5.204 / +0.128 | +1.163 |
| 3 | 15,390 | +0.682 / +0.154 | +2.349 / +2.070 | +5.160 / +0.101 | +1.128 |
| 4 | 15,384 | +0.682 / +0.160 | +2.367 / +2.063 | +5.821 / +0.093 | +1.163 |
| 5 | 15,334 | +0.682 / +0.089 | +2.349 / +2.070 | +5.557 / +0.064 | +1.163 |

The 80 MHz worst setup is now the PSRAM1 read capture (+0.682, the same in every seed) in seeds 2-5 and, in SEED 1,
vidcont vaddr into spritec's select list (+0.662). SEED 1: 16,190 registers, 146 M10K, fit_floor PASS, check_map 59
checks 0 failures. 1,251 ALMs under the 16,600 budget.

Verification: vidcont lockstep 8 seeds x 50M cycles, about 2.14e9 checks each, 0 mismatches; spritec and compositor
2M cycles, 0 mismatches; sim/mutants.sh 16 of 16 caught, adding pc_lbaddr (the line buffer address without the p_
stage), pc_txten (a compositor input without it) and pc_fbmode (a black fallback term without it). The sim/mem bench
is unaffected (rtl/mem unchanged since F16).

Scratch measurements of the same work, not committed: F10 (synth/x68000_l3, F11's tree plus SAFE_STATE_MACHINE,
PRE_MAPPING_RESYNTHESIS and PHYSICAL_SYNTHESIS_REGISTER_DUPLICATION OFF) 15,185 ALMs, 80 MHz -1.000 (TNS -30.169):
smaller and slower, so not taken.

#### 2026-11-23, Task 2 (auto disk change): budget recovery, F40 and F41

- F39 16,846 ALMs (bridge watchdog at the old width). F40 = HEAD 8ab10ee (watchdog on a 1 ms tick, 17-bit prescaler,
  12-bit count): 16,780 ALMs (-66), M10K 146, setup 0.682, hold 0.042 (worst of the four corner models), recovery 8.52,
  removal 0.455, min pulse 0.781. core_bridge_cmd 237.4 ALMs. Over the 16,600 budget by 180.
- Probe cost measurement, one fit per group removed (same seed, run in parallel): W3 frame/sprite counters and hash
  16,598 (-182); row 8 PPI trace 16,794 (+14); F30 VRAM-area write counters and data table scan 16,385 (-395).
  Noise: X68K_top has identical RTL in every run and ranges 13,827-14,033 ALMs, so the whole-design deltas are not
  additive. Own cost (x68000_pocket self + osk + media): W3 about 50, PPI about 40, F30 about 219 ALMs.
- Owner approved removing all three groups (not X68000-visible; the overlay words they fed read 0). F41 (16,499 ALMs,
  hold 0.113) was measured with the W1 floppy word dead: the removal had dropped the f_addr/f_dbus capture, so fc_n,
  fc_d and fc_s were constant 0 and folded away. Not a valid number. F41b (commit 8ac1583, capture restored, fitted
  in a clean worktree): 16,434 ALMs (-346 vs F40), M10K 146, setup 0.682, hold 0.092 (worst of the four corner
  models), recovery 9.52, removal 0.523, min pulse 0.781; 166 ALMs under 16,600 (target <= 16,450 met, 16 spare).
  Per entity: x68000_pocket self 652.9 -> 493.6, osk 351.7 -> 319.4, media 474.0 -> 471.8; X68K_top 13,882 with
  identical RTL (noise range 13,827-14,033). Kept: W1 floppy word (fc_*) with its f_addr/f_dbus capture, T5-T8 media
  state, the FDD1 size word (T7), `dbg_nog8`, dbg_dbus (feeds fc_d/fc_s). Removed with the groups: X68K_top's dbg_dma
  port.

#### 2026-11-24, Task 8 (auto disk change): F42

F42 = HEAD 4f3f85b plus one syntax fix in `rtl/pocket/x68_media.sv` (the mount_ev genvar loop wrapped in
generate/endgenerate with `g = g + 1`: Quartus rejected the bare `for (...; g++)` at module level, the simulators did
not; same logic). Main tree `synth/x68000`, Quartus 25.1std Lite, all cores. 16,357 / 18,480 ALMs (-77 vs F41b's
16,434: within the +-200 ALM whole-design fitter noise, so the swap engine's cost is not
separable by whole-design delta; its own entity is 57.9 ALMs), M10K 147 (146 + the `sizes` RAM), 243 ALMs under the
16,600 budget. fit_budget OK. Every slack positive: setup 0.682 (80 MHz, PSRAM1 read capture), hold 0.108 (worst of
the four corner models), recovery 7.058 (clk_scan), removal 0.439, min pulse 0.781 (altera_pll_i general[0] vcoph[0], as F41b), TNS 0.
The fit used the main tree's uncommitted `synth/x68000/x68000.qsf`; its only differences from HEAD are a `TOP_LEVEL_ENTITY apf_top` line
(already set by the sourced `synth/x68000_core.qsf`) and Quartus's LAST_QUARTUS_VERSION stamp (logic-neutral).
Per entity (fitter, ALMs, self): x68_disk_swap 57.9, x68_media 272.5 (3 M10K: rbuf, wbuf, sizes), x68000_pocket
465.7 (F41b 493.6), fdu 1,912.5 (self 657.3 + fdu_fdc 1,255.2), core_bridge_cmd 221.1, x68_apf 51.6, X68K_top 13,913.8
(F41b 13,882). F41b's x68_media figure of 471.8 does not compare with this table's 272.5: the parser's earlier
grouping is not recorded, so the media delta is not claimed. The `sizes` 16x32 RAM sits in an M10K
(`altsyncram:sizes_rtl_0`, 1 M10K). Path fdu `ss.ss_idle` (pFDBUSY / img_busy) into x68_disk_swap, targeted
report_timing, slow 85C model: setup 13.707, hold 4.816.

#### 2026-11-24, auto disk change: F43 and F44

- F43 = HEAD f42c9d9, main tree: 16,600 / 16,600 ALMs (at the cap), M10K 147, hold -0.008 (Fast 1100mV 0C, general[1]
  divclk): gate failed, not packaged.
- Baseline for F44, worktree fit of 0d8c597 (f42c9d9 plus the one-line x68_disk_swap candidate fix, no logic beyond
  that 2-bit term): 16,342.5 ALMs, every slack positive (hold 0.101). Almost the same RTL as F43, 257 ALMs fewer:
  the whole-design number moves by that much between near-identical builds, so only per-entity numbers count.
- Kept, 485f820: x68_input's controller synchronisers (cont1-4 key, joy 1/3/4, trig 3/4) and the top's right-stick
  synchroniser `s_rj1` from synch_3 to synch_2 (common.v's two-stage one). The words change once per Pocket poll and
  arrive one 25 ns clock earlier; nothing the X68000 or the owner sees changes. Measured on the same seed, worktree
  fits of 0d8c597 without and with it: x68_input 439.4 -> 424.5 ALMs (958 -> 801 registers), s_rj1 48 -> 32
  registers, whole design 16,342.5 -> 16,332.0. Benches: sim/pocket/run.sh PASS (tb_input's 8 keyboard steps through
  the changed synchronisers).
- Tried, not kept: `set_instance_assignment -name OPTIMIZATION_TECHNIQUE AREA` on the Pocket layer (x68_input, osk
  overlay, media, core_bridge_cmd, disk swap, apf, XE1AP, io_pad_controller, io_bridge_peripheral) and, in a second
  fit, on the 40 MHz core blocks (DMA63450, fdu, MFP, diskemu, jt51, rp5c15, scc, INTcont, X68mmapCV, e6258, fx68k).
  Analysis & Synthesis gave the same netlist as without them (identical per-entity ALUT and register counts in both
  map reports): under `OPTIMIZATION_MODE "AGGRESSIVE PERFORMANCE"` the per-instance technique has no effect here.
  Never committed.
- Measured, not changed: the debug overlay's whole cost. A worktree fit of 0d8c597 with the overlay's `dbg_on` tied
  low (so every debug word and the logic feeding only them is removed): 15,600.5 ALMs, -742 against the baseline
  (x68000_pocket self 487.2 -> 314.1, osk overlay 299.6 -> 123.9, X68K_top self 1,376.5 -> 1,035.6, vidcont 1,215.6
  -> 1,148.5). Removing it, or any of its words, is the owner's decision: the disk change checklist reads W3.
- F44 = HEAD 485f820, main tree `synth/x68000` (with its uncommitted qsf, logic-neutral as for F42), build/f44_all.sh:
  16,332 / 18,480 ALMs (268 under the 16,600 budget), M10K 147, fit_budget OK. Slacks, worst of the four corner
  models: setup 0.682, hold 0.024 (general[0] divclk), recovery 9.016, removal 0.321, min pulse 0.781. Per entity:
  x68000_pocket self 480.8, x68_input 424.5, osk 319.7, x68_media 276.7, core_bridge_cmd 227.8, x68_disk_swap 64.8,
  X68K_top 13,894.9 (self 1,351.7), DMA63450 1,993.7, fdu 1,900.5. Gate passed; packaged.

#### 2026-11-30, F45: release build without the Debug info overlay (owner's decision)

- `quartus_map --verilog_macro=X68_RELEASE=1` (build/f45_run.sh) ties status[40] (Debug info) and status[41] ("On, no
  G8 fix") to 0 at the two places x68000_pocket reads them; synthesis removes the overlay's words and what feeds only
  them. Without the macro the netlist source is the Debug build's. `PKG_NAME=MillieX68000 python tools/package.py`
  also drops the "Debug info" menu entry and the "(debug build)" description. The fallback raster and the bridge
  watchdog stay.
- F45 = a3d8165 plus this change, main tree (same qsf as F44): 15,434 / 18,480 ALMs (1,166 under the 16,600 budget;
  -898 against F44, which includes fitter variance), M10K 147, DSP 9. Slacks, worst of the four corner models: setup
  0.682, hold 0.110, recovery 9.323, removal 0.437, min pulse 0.781. Per entity: x68000_pocket self 318.5 (F44
  480.8), osk overlay 137.6 (319.7), X68K_top 13,422.5 with self 957.4 (13,894.9 / 1,351.7), vidcont 1,218.7,
  x68_input 436.5, x68_media 254.1, core_bridge_cmd 211.4, x68_disk_swap 64.7, DMA63450 1,944.9, fdu 1,899.0. The
  gate (budget, overlay under 200 ALMs, every slack positive) passed; packaged as uniplexed.MillieX68000.

#### 2026-12-01, F47: the disk set mask was a constant 7F on hardware

- Seen on hardware (F44/F45): W3's set mask 7F for Gradius (1 disk) and SF2 (4), so the engine could mount a slot
  with no file. Every simulation read the right mask.
- Cause: `x68_media` only ever wrote ones into `set_mask`; synthesis removed the register ("Stuck at VCC due to
  stuck port data_in", map report, Power-Up Don't Care on). The initial value 0 holds in Icarus only.
- A temporary Debug probe on hardware showed APF's data table as documented: positional in data.json's order, size 0
  for an empty slot, no 008A for one at a cold load. Probe not committed.
- Fix: `set_mask <= 0` when the data table scan starts. No bench can fail on it; the check is the map report
  (`set_mask` in no removed-register table, build/f47_check.sh), part of both build gates.
- Fits: release 15,503 ALMs (+69 on F45), slacks setup 0.682, hold 0.049, recovery 7.328, removal 0.329, min pulse
  0.781. Debug: seeds 1 and 2 gave 16,609 and 16,618 (over 16,600); seed 3 (`quartus_fit --seed=3`, not stored in
  the qsf) 16,559, slacks 0.682 / 0.050 / 8.339 / 0.278 / 0.781. M10K 147, DSP 9. The earlier fits had x68_disk_swap
  partly folded away by the constant mask.
- Benches: sim/pocket/run.sh PASS (media 143, disk_swap 635). The full-scale run was stopped by the owner after the
  media and swap benches; x68_disk_swap is unchanged. Hardware check of the fix
  (2026-12-01, Debug core): Gradius W3 `05010000`; SF2 in a fight after two automatic changes `6A0F2100`. Passed.

#### 2026-12-01, F48: pad Start also sends F1 (player 2: F2)

- `x68_input.sv`: while the on-screen keyboard is hidden and the pad mouse is off, Start holds HID usage 0x3A (pad 2:
  0x3B) in the key scan; Start stays RUN. input.json label "Run / F1 / Mouse".
- Fits: release 15,458 ALMs (seed 1; -45 on F47, placement noise), slacks setup 0.682, hold 0.098, recovery 8.835,
  removal 0.388, min pulse 0.781. Debug 16,461 (seed 3; -98 on F47), slacks 0.682 / 0.102 / 7.583 / 0.346 / 0.781.
  M10K 147, DSP 9. The change's own cost is below the noise between fits and was not isolated.
- Benches: `tb_input` failed first on the new cases, then passed; sim/pocket/run.sh PASS. Not yet run on hardware
  (docs/hw-tests.md).

#### 2026-12-01, F49: D88 images load at the drive's pace on the Pocket's bridge

- Seen on hardware (F48): a game from a D88 image started after 2-3 minutes, the DIM/XDF version in seconds.
- Cause (sim/fdd `d88_stream`, SD latency 3 ms): fdu serves a D88 in step with the rotation and reads the image in
  512-byte windows through the sd_* interface. The bridge takes milliseconds per window, longer than the gap between
  two sectors, so the byte ticks of a sector passed while its window loaded and the next ID was missed: one lost turn
  per sector, a cylinder in 1.5 s instead of 0.17 s. Table rebuilds at head switches lost a turn too.
- Change: `fdu.vhd`'s rotation counter stops while a D88 command has an SD transfer in flight (`timed` and
  `ss /= ss_idle`). IDs, sector order and index counts are those of a zero-latency image; only wall time stretches.
  At 3 ms a cylinder takes about 0.32 s (a check in `d88_stream` fails above 0.6 s). The index period stretches
  during a transfer, a departure from 360 rpm that the old behaviour (a lost turn per sector) exceeded.
- Benches: all 21 `tb_fdu` scenarios, `run_ipl_insert.sh` (5 variants) and the four `run_sasi.sh` scenarios PASS. Lockstep:
  fdu's transcripts and written images with and without the change are byte-identical on seeds 2, 5, 14 and 16
  (300 commands each); the comparison against upstream was not rerun for this change.
- Fits: release 15,563 ALMs (seed 1; +105 on F48, placement noise on a 2-5 ALM change), slacks setup 0.682, hold
  0.091, recovery 7.771, removal 0.453, min pulse 0.781. Debug 16,581 (seed 3, first try; 19 under budget), slacks
  0.682 / 0.038 / 8.956 / 0.425 / 0.781. M10K 147.
- Open, found while tracing: fdu's 2HD rotation is 83.3 ms per turn (blen sysclk*8/1000, 8 us per byte); upstream's
  FDemu turns in 167.3 ms (360 rpm, measured once the D88 is mounted). Software on a D88 sees 720 rpm. Doubling blen for
  2HD adds ~167 ms per cylinder (a disk in about 40 s); the other media modes were not measured. Owner to decide.
  Also slow on D88: the table is rebuilt (9 SD reads) at every head switch, cylinder and after every sync.

#### 2026-12-02, F50: D88 speed switch (fast by default, real drive on request)

- Menu: "FDD wait / D88" (was "FDD wait (XDF/DIM)"), the four wait values plus the same four with "D88 real"
  (word 0xF0000004 bit 17 = status[49]). No new entry: the release already shows the 11 the Pocket allows.
- fdu `d88_real`: off (default), a D88 turns at twice the drive's speed, as F42-F49 did (2HD 83.3 ms per turn, byte
  every 8 us); on, every byte takes two of those: 166.7 ms, 16 us, 2D/2DD 200 ms and 32 us, matching upstream's
  FDC_timing bit rates (BR_360_H, BR_300_D) and, for 2HD, the 167.3 ms measured on upstream's FDemu. Only a D88 unit
  is affected; XDF/DIM stay untimed.
- Accepted difference at the default: software on a D88 sees 720 rpm (2HD) and half the byte time (a polled, non-DMA
  transfer has half the time per byte; a protection that times the rotation reads half). Owner's choice: fast by
  default, the real speed one setting away. No title is known to fail.
- First build: the switch did nothing. `x68_apf` kept status[48:32] only, synthesis removed fdu's `half` register
  ("Lost fanout") and both bitstreams were byte-identical to F49's. The floppy benches drive `d88_real` directly.
  Fixed (register to 18 bits); `tb_apf` now checks word 0xF0000004 up to status[49] (failed before the fix) and
  the build gate rejects a map report that removed `fdu:fd|half` (build/f50_check.sh).
- Benches: `d88_rotation` (83.3 ms) and `d88_rotation_real` (166.7 ms, failed before the change). All 23 `tb_fdu`
  scenarios PASS at the default; with `-gD88REAL=1` the 15 D88/controller scenarios give 14 PASS and one FAIL,
  `d88_read`: its first Read ID returns R=8 (a sector of that track) instead of R=1, the ID that passes first at
  that instant with the slower turn. `run_ipl_insert.sh`, `run_sasi.sh` (4) and sim/pocket/run.sh PASS. Lockstep
  against upstream not rerun.
- Fits: release 15,461 ALMs (seed 1), slacks setup 0.682, hold 0.088, recovery 7.787, removal 0.404, min pulse
  0.781. Debug 16,399 (seed 3), slacks 0.682 / 0.093 / 7.934 / 0.371 / 0.781. M10K 147, DSP 9.

#### 2026-12-02, F51: D88 at the real drive's speed by default, turbo opt-in (menu only, no new bitstream)

- Owner's rule, reversing F50's "fast by default": where the X68000 and the core disagree, the X68000 wins, even if
  the core gets slower.
- `interact.json`, "FDD wait / D88": default 0x20000 (bit 17 = status[49], D88 real); the first four options are now
  the real speed under their plain names, the last four are "D88 turbo". The option order keeps the meaning of the
  saved index (persisted list values are option indices). `tools/package.py` asserts the default.
- Packages `build/f51_release.zip` and `build/f51_debug.zip`: F50's bitstreams, only `interact.json` differs.
- Open: `tb_fdu` `d88_read` fails with `-gD88REAL=1` (F50) and the lockstep against upstream was not rerun; that
  path is now the default. Hardware (2026-12-02, owner): on the release core "Disable" loads slower than "D88
  turbo", so the new default is in effect.
- Not changed: "FDD wait" for XDF/DIM still defaults to Disable.

#### 2026-12-02, F52: every floppy at the real drive's settings by default (menu only, no new bitstream)

- Menu "Floppy speed" (was "FDD wait / D88"): "Real" (0x38000: head-move and byte waits for XDF/DIM, D88
  real rotation), "XDF/DIM turbo" (0x20000), "D88 turbo" (0x18000), "Turbo drives" (0, the default: owner's decision after trying "Real"
  on hardware, 2026-12-02; "the X68000 wins" rules the core's design, speed settings are a separate matter). The
  seek-only and data-only wait options are gone. The hard disks have no speed setting.
- Limit: XDF/DIM at "Real" has the waits but no rotational wait (neither has upstream's XDF path). Planned as F53.
- Packages `build/f52b_release.zip` and `build/f52b_debug.zip` (turbo default; `f52_*` had "Real" as default and
  passed on hardware with SF2): F50's bitstreams, only `interact.json` differs.
- Bench: the committed `sim/fdd/tb_fdu.vhd` of F50 held its edit three times and did not analyse; repaired, so F50's
  bench claims cannot be reproduced from commit 9fad6a9 as it is (its RTL has the edit once). New generic `WAITS`;
  `run.sh` takes `STOP` (the real-speed `wrong_cyl` runs past 6 s). At the real rotation `d88_read`'s first Read ID
  checks only ST0-ST2, C and H (the ID under the head depends on the angle) and `d88_stream` allows 800 ms per
  cylinder (607.8 ms seen with waits; 600 ms stays for the turbo).
- Results: all 22 scenarios PASS at the turbo and with `-gWAITS=1 -gD88REAL=1` (44 of 44). Lockstep against upstream
  not rerun.

#### 2026-12-02, F54: every sector written to the card was shifted by 4 bytes

- Seen on hardware (F52b), the first floppy write checked byte for byte: two copies of Gradius whose AUTOEXEC.BAT
  writes TEST.TXT. The card changed, but each written 512-byte block held its data 4 bytes early ("WRITETEST" read
  "ETEST"), its last word the block's first; FAT and directory corrupted, the D88's sector headers overwritten
  ("invalid media"). Affects every write through the bridge buffer: floppies, SASI/SxSI, SRAM save. Game images on
  the card were never written (only the two test disks carry the Pocket's clock as modification date).
- Cause: `io_bridge_peripheral` sends `bridge_rd_data` before it pulses `bridge_rd`, so a transaction carries the
  word latched by the previous pulse (as `core_bridge_cmd` does). `x68_media` read `wbuf` on every clock.
- Fix: `wbuf` is read on `bridge_rd` only. `sim/pocket/tb_media.sv` now models that protocol (it had sampled a few
  clocks after the address, which hid the shift): 2 checks failed before the fix, all Pocket benches pass after it.
- Fit (2026-12-03): release 15,420 ALMs, Debug 16,412 (seed 3, first try; budget 16,600), M10K 147, `wbuf` still
  block RAM, worst-case slack non-negative in both (release setup 0.682 / hold 0.050, Debug 0.682 / 0.077 ns).
- Hardware (2026-12-03): both write-test disks hold TEST.TXT ("WRITETEST"). Each image differs from the original
  in 26 bytes only: the FAT entry, the directory entry and the file data; no other byte of the written blocks and no
  D88 sector header changed. SASI/SxSI and SRAM writes use the same path but are not yet checked on hardware.
- F53 stays reserved for the XDF/DIM rotational wait.

#### 2026-12-03, F55: a SASI write after another write lost its first byte

- Seen on hardware (F54): after Human68k 3.02 FORMAT initialised a blank 10 MB SASI disk, the boot area (0x000-0x3FF)
  matches FORMAT.X byte for byte, but the partition table at 0x400 reads `00 36 38 4B` instead of "X68K", and FORMAT
  keeps reporting broken management information. "Save SRAM" in the same session wrote a valid `sasi.ram`.
- Cause: `sasidev` pulses `syncreq` and frees the bus without
  waiting for the flush. If the next command's first byte arrives while the block is being flushed, the request is left
  pending; when the flush ends, `diskemu` (`when es_sasi`) clears `sasi_bufbusy` unconditionally for one `sys_ce`
  before taking it, `sasidev` advances `bytecount`, and byte 0 is never stored. A read would take a stale byte 0 the same
  way. `es_sasi2..5` (SxSI) are written alike. Upstream's `diskemu.vhd` has the same lines; the Pocket's slower card
  flush opens the window.
- Fix: on `sasidone`, channel N keeps `bufbusy` set while it has a request pending (`es_sasi`..`es_sasi5`). A
  deliberate difference from upstream, whose host then waits out the write-back instead of losing a byte.
- Bench: new `sasi_race` and `sxsi_race` scenarios in `sim/fdd/tb_sasi.vhd` (write, at once another write, at once a
  read; no lockstep, `-gDRIVE` picks the instance driven and checked). Upstream's logic fails them (2 and 8 checks;
  the unfixed core did the same); the fixed core passes. `sasi_read`, `sasi_write`, `sxsi_rw` and `sram_ls` still pass
  in lockstep with upstream. The bench had known the read half of this race and waited it out (`settle`).
- Fit (F55): release 15,623 ALMs, Debug 16,573 (budget 16,600: 27 spare), M10K 147, `wbuf` still block RAM,
  worst-case slack non-negative in both (release setup 0.682 / hold 0.027, Debug 0.682 / 0.097 ns). Packages in
  `build/f55_release.zip` and `build/f55_debug.zip` (main checkout).
- Hardware retest (2026-12-03): the byte-0 loss is gone ("X68K" header intact, FORMAT's initialisation accepted,
  partition formatted and system transferred), but a second fault showed up, F56 below.

#### 2026-12-03, F56: a SASI write to a block a read had loaded was never flushed

- Seen on hardware (F55): FORMAT initialised and partitioned the disk without an error and transferred the system
  (partition boot sector at 0x2100, FAT, root directory with volume "test", HUMAN.SYS, COMMAND.X all on the card), but
  the partition entry at 0x410 is zero, so after a reset Human68k gives the disk no drive letter (`C:` invalid,
  HD_MAX = 1 in SWITCH). Image and SRAM kept in main checkout `build/hdd-f55-evidence`.
- Cause: the SASI buffer holds one 512-byte image block and writes it back only if `wrote` is set. A write that hits
  the loaded block sets `sasibufwr` but not `wrote`; `wrote` is only set when a write miss loads the block. So when a
  read loads the block first (FORMAT reads sector 4, adds the entry, writes sector 4), the write stays in the buffer
  and is dropped when another block is loaded. Upstream SASI has the same lines; upstream's SxSI paths set `wrote` on a
  hit, which is the fix.
- Fix: `wrote:='1'` on the SASI write hit. A deliberate difference from upstream SASI, matching its SxSI code.
- Bench: new `sasi_rmw` scenario (read block 4, write block 4, read block 40, read block 4 back; no lockstep). The
  unfixed core and upstream fail it (2 checks: read-back and image); the fixed core passes (1,116 checks). The other six
  scenarios still pass (lockstep ones in lockstep); `MUT=1` makes `sasi_rmw` fail.
- Fit (F56): release 15,732 ALMs, Debug 16,411 (budget 16,600), M10K 147, `wbuf` block RAM, worst-case slack
  non-negative (release setup 0.682 / hold 0.098, Debug 0.682 / 0.097 ns). The ALM moves against F55 (+109 release,
  -162 Debug) are placement variance for a one-bit change. Packages in main checkout `build/f56_release.zip` and
  `build/f56_debug.zip`.
- Hardware retest (2026-12-04): passed. FORMAT initialises and partitions a blank disk, Human68k gets `C:` after a
  reset, a copied file is still there after quitting the core, "Load SRAM" and Reset.

## F57: fast video modes stretched to 62 Hz (2026-12-04)

- Problem: Chase H.Q. (62.18 Hz, 257 lines) and Heavy Nova (65.49 Hz, 244 lines) go black; the Pocket's screen
  takes up to 62 Hz.
- Design: `rtl/video/mister_sync.sv` and `x68k_native_crtc.sv` are now patched copies of upstream (qsf points
  there). With the stretch on, `mister_sync` holds VCOUNT at the last line (vertical blank) until the frame has
  lasted `frame_min` scan clocks, counted on the scan clock; frames already longer are untouched (same signature as
  upstream). The CPU sees a longer vertical blank, as a taller R04 would. `frame_min` per PLL family
  (`x68k_video_clock.active_family`): 0 = 1,121,806 (69.552 MHz), 1 = 626,832 (38.864), 2 = 812,096 (50.350),
  3 = 1,213,687 (75.249). `FALLBACK=1` gives 61.46 Hz (SF2's 632,320 less 64, scaled): 1,131,511 / 632,256 /
  819,122 / 1,224,188. Both games then run 258 lines = 627,456 clocks (61.94 Hz).
- Menu: status[79] (settings word 0xF0000008 bit 15) = original Hz. Folded into "Video mode" (four options) because
  a twelfth entry is not shown by the Pocket; default 0 = stretch on.
- Bench: `sim/video/run_stretch.sh` (tb_stretch.sv, Icarus): frame lengths for SF2, Chase H.Q., Heavy Nova with the
  stretch off and on, family 3 at 31 kHz, a PLL relock mid-frame, toggling the option, 15 and 31 kHz interlace;
  a 64-bit signature over every CRTC output matches upstream wherever the stretch must not act. `MUT=1` (limit
  ignored) fails. `sim/pocket/tb_apf.sv` checks status[79]. Mutants of the reviewer's gaps (counter not reset,
  VPSTART moved, field not toggling) fail the fixed bench.
- Review (fresh reviewer, whole branch): bench gaps fixed (relock case tested nothing, weak signature, no
  interlace). Ruling: R09 past the original R04 fires in the added lines, as on a taller R04; hardware check listed.
  Deferred minors: spurious V-DISP if R06 >= R04 during added lines; interlaced fast modes alternate VS-VS at
  62.06 Hz; a fast-clear busy may stick if the option is toggled mid-clear; off by one at exactly frame_min;
  scan_family reaches the comparator unsynchronised (static while scanning, safe).
- Fit (F57): release 15,521 ALMs, Debug 16,462 (budget 16,600), M10K 147; worst-case slack non-negative (release
  setup 0.682 / hold 0.032, Debug 0.682 / 0.034 ns). Packages in main checkout `build/f57_release.zip` and
  `build/f57_debug.zip`.
- Hardware (2026-12-05): Chase H.Q. shows and plays at 62 Hz (F57 Debug) and at 61.46 Hz (F58, a release test build
  with `FALLBACK=1`, 15,723 ALMs, not kept); 62 Hz stays. A leftover text line at the bottom flickers at both rates
  (open). Heavy Nova shows the game with a flickering line at the top left; "original Hz" makes both games black.

## F58: no line events into stretch lines (2026-12-05)

- Symptom: with the F57 stretch, Heavy Nova shows a flickering line at the top left, and a text line at the bottom
  of Chase H.Q. flickers.
- Cause: every added line sent HCOMP to the render side, so vidcont's raster counter, the R09 raster interrupt
  compare, the sprite engine's line and the fast clear all saw 258 lines a frame instead of the program's 244 or
  257. A raster interrupt the program placed past R04 (never taken on the real machine) fired every frame. This
  overrides the F57 ruling that it would act "as a taller R04 would": the real machine runs the original R04.
- Fix: `mister_sync` raises HCOMP only on a line that is not a stretch line; the added lines are still blank with
  H-sync running, and VPSTART still comes with the wrap. The renderer sees upstream's exact line sequence, just a
  longer pause before VPSTART. Also clears the F57 deferred minor about a stuck fast clear.
- Bench: `tb_stretch` counts HCOMP between VPSTARTs and requires LINES; RED on F57 (258 against 257 and 244), GREEN
  now, same-as-upstream pairs unchanged, `MUT=1` still fails.
- Fit (F58): release 15,695 ALMs, Debug 16,598 (budget 16,600, 2 to spare), M10K 147; worst-case slack
  non-negative (release setup 0.682 / hold 0.068, Debug 0.682 / 0.012 ns). Packages in main checkout
  `build/f58_release.zip` and `build/f58_debug.zip`. Hardware (2026-12-05): both games play. The flickers (Chase H.Q. text line under the game, Heavy Nova top-left
  line) are unchanged by F58, so not the stretch; cause open (hw-tests.md). F58 stays for fidelity.

## F59: Heavy Nova's short box held open to 256 lines in Native framing (2026-12-05)

- Symptom: Heavy Nova (R04 243) shows a flickering line at the top left in both framings; Chase H.Q.'s bottom
  text shimmers only in "Stretch" framing. Overlay on F58 Debug, Chase H.Q.: G4 = 400103C0 (R04 256, R06 16,
  R07 240), V0 = 203D0210 (VMODE 00, not interlace), 256 x 224 sent.
- Finding (escalated review): the renderer and the picture lines are identical in both framings; only the height
  sent to the Pocket's 256-line scaler slot differs (Stretch: R06-R07 window, 224; Native: box, 256). Heavy Nova's
  box is clipped to R04, 243 lines, in both. Frazilpop saw the same line and fixed it by sending 256 lines
  (`b040bbc`). Why the Pocket shimmers a short window is unknown (SF2 also sends 224 in Stretch).
- Fix: `mister_sync` `box_hold`: at 15 kHz with R04 in 192..255, during stretch lines the box stays open up to line
  256, so Native sends 256 lines (added lines black). Frames the stretch does not lengthen are unchanged.
  ponytail: 15 kHz only; a short-box 31 kHz mode is not covered.
- Bench: `run_stretch.sh` checks box and window lines per frame, adds `on_chase_hw` (hardware registers) and
  `on_zero`; RED `on_heavynova: 243 box lines in a frame, expected 256`, GREEN all PASS, same-as-upstream pairs
  unchanged, `MUT=1` fails.
- Fit (F59): release 15,666 ALMs, Debug 16,574 (budget 16,600), M10K 147; worst-case slack non-negative (release
  setup 0.682 / hold 0.099, Debug 0.682 / 0.034 ns). Packages in main checkout `build/f59_*.zip`.
- Hardware: installed on the SD in both cores (2026-12-05, bitstreams verified byte for byte, uncached read);
  Heavy Nova looks right with "Native" (owner's report). SF2 is fine too (owner's report): no bottom-row problem to report.

## F60: "Stretch" framing removed from the menu (2026-12-05)

- Symptom: changing to "Stretch" in game leaves a static copy of the last lines under the picture (Chase H.Q.,
  SF2).
- Cause: "Stretch" sends 224 lines into the 256-line scaler slot; the Pocket does not scale them and the other
  rows keep earlier frames. It gave no larger picture than "Native".
- Change: `interact.json` only: "Video mode" has "Native" (0x20, default) and "Native, original Hz" (0x8020).
  A saved "Stretch" setting on a Pocket needs "Native" chosen once or "Reset all to default".
- Packages `build/f60_release.zip` and `build/f60_debug.zip`: F59's bitstreams, only `interact.json` differs.
  Installed on the SD in both cores (verified, uncached read). Hardware: passed (owner's report, 2026-12-06).

## F61: "60 fps 31k" options removed from the menu (2026-12-06)

- Symptom: Lemmings (768 x 512) shows moving horizontal streaks on the right of some lines with a "60 fps 31k"
  setting (75.25 MHz scan clock, about 37.6 MHz pixels on the 40 MHz video bus); none with "Normal, original".
- Cause: not established. The streaks reach into the debug overlay, so the pixels are lost after it.
- Change: `interact.json` only: "CPU / video frequency" has "Normal, original" (default) and "Turbo, original".
  The RTL setting (status[1]) stays. A saved 60 fps value needs a menu choice or "Reset all to default".
- Packages `build/f61_release.zip` and `build/f61_debug.zip`: F59's bitstreams; menu as F60 plus this change.
  Not yet installed or tried on hardware.

## F62: a manual disk change no longer loses a written sector (2026-12-06)

- Symptom: after the menu loads another file into FDD0/FDD1 (008A for slot 1 or 2) the slot names the new file while
  fdu still holds the old disk's 512-byte sector window until its mist_mounted changes (the long pulse, 0.42 s).
  A write fdu flushed in between was acknowledged and went to the new file's sector.
- Change: `x68_media` takes the floppies' mist_mounted (`fd_mist`, the top's `img_mounted_d`) and holds a drive's
  sector writes from the 008A until the pulse has risen and fallen; those writes are acknowledged and not sent (the
  old disk's sector, lost as its file is gone from the slot). A write already issued before the 008A is left alone.
- Bench `sim/pocket/tb_media.sv` (173 checks): the unmodified `x68_media` fails 8 of them; with the change it passes;
  two mutants (release on any fall, never release) fail. `sim/pocket/run.sh` all pass.
- Fit (seed 3, Debug / release): 16,560 / 15,875 ALMs, 147 M10K both; setup +0.682 ns, hold +0.090 / +0.075 ns.
  Packages `build/f62_debug.zip`, `build/f62_release.zip` (menu as F60 and F61). Not yet installed.

## F63: the SRAM as APF's nonvolatile save slot (2026-12-06)

- Before: the SRAM was loaded and saved by hand ("Load SRAM" / "Save SRAM", a `.ram` file picked in the browser).
- Change: data.json slot 5 is `nonvolatile`, `sram.sav`, 16 KB at bridge 0x2000_0000, not deferload. APF writes it in
  before the core runs and reads it out at Quit, sleep and power off. `rtl/pocket/x68_sram_slot.sv` serves the bridge on
  port B of `rtl/mem/sramram_dc.vhd` (8192 x 16, own clock, same init file). `x68_media` writes 16384 into the slot's
  data table entry (index 11, `SAVE_INDEX`, checked against data.json by `tools/check_save_slot.py`) every 8 clocks after
  the scan: with no file APF leaves it 0 and would write nothing back. The menu loses "Load SRAM" and "Save SRAM"
  (the list is "Disk / buttons"); diskemu's SRAM load/store is tied off (status[13]/[14] free). File bytes are as
  sramcont stored them, so an old `.ram` is a valid `sram.sav`.
- Benches: `tb_sram_slot` (12,292 checks: load, window, read-ahead unload; byte order and timing mutants fail),
  `tb_media` (VD3 no longer mounted, size entry written only after the scan). `sim/pocket/run.sh` all pass.
- Fit (seed 3), Debug / release: 16,221 / 15,438 ALMs (F62: 16,560 / 15,875), 147 M10K; setup +0.662 / +0.682 ns,
  hold +0.092 / +0.101 ns. Packages `build/f63_debug.zip`, `build/f63_release.zip`. Not yet on hardware.

## F64: raster copy stop waits for the memory side (2026-12-06, built on F63)

- `rtl/video/rastercopy.vhd` replaces upstream's: a stop with a block in hand goes to `st_DRAIN` until its
  acknowledge, and a start in the clock of a stop is ignored. Bench `sim/rcpy` (random start/stop against a model of
  `tv_burst`'s request rule): upstream loses about 2,350 requests per seed; the patch loses none (4 seeds); two mutants
  fail. See "Open: raster copy stopped mid-block" in `hw-tests.md`.
- Fit: Debug 16,243 ALMs, setup +0.682 ns, hold +0.089 ns. Release: first seed 15,420 ALMs but hold -0.018 ns on a PLL
  divclk; seed retry closed it: 15,446 ALMs, setup +0.682 ns, hold +0.118 ns. Packages `build/f64_debug.zip`, `build/f64_release.zip`.

## F65: 62.5 to 48 kHz audio resampler (2026-12-07)

- `rtl/pocket/audio_resample.sv`: 32 taps x 96 phases between the machine's mix and `audio_i2s`, one DSP block.
  Coefficients from `tools/gen_resample.py` (window evaluated at the sinc's continuous position).
- Bench `sim/audio/test_resample.py`: bit-exact against its model, 32 seeds, 196,578 outputs and 196,514 transmitted
  samples, 0 mismatches, 79,674 of the positions steered by the predictor; eight mutants fail.
- Images folded into 0-20 kHz, A-weighted, 11 MAME recordings (`sim/audio/results_aweight.txt`, row `rtl`): 73 to
  83 dB under the signal, against 13 to 28 dB for the sample-and-hold of F64. That row assumes the ideal phase sequence.
- Using the measured position as it is does not give that sequence. The synchronised LRCK edge wobbles by a clock or
  so, and near a phase boundary the phase flips (steps of 124, 125 and 126). With the positions logged by the bench,
  one start offset of four did this and lost up to 40 dB (10 kHz tone 45.6 dB instead of 86.7, games 53 to 63 dB). The
  RTL now predicts the position (last + 125/96) and moves one step only when the measurement is two or more away,
  which gives the ideal figures again on both offsets measured.
- The first version, with a separate rounding adder after the accumulator, crashed Quartus 25.1 synthesis
  (`opt_op_add.cpp`, adder balancing). Starting the accumulator at one half removes that adder.
- Fit, Debug / release (seed 2): 16,571 / 15,711 ALMs (F64: 16,243 / 15,446), 157 M10K, 10 DSP; setup +0.682 /
  +0.682 ns, hold +0.100 / +0.083 ns. Debug is 29 ALMs under the 16,600 limit. Packages `build/f65_debug.zip`,
  `build/f65_release.zip` (versioned 0.5.1). On the Pocket the same day the owner reported that it sounds good.

## Clocks (Task 10)

PLL limits, Cyclone V Device Datasheet (683801, 2023.05.23), table 31, -C8: fVCO 600-1300 MHz (footnote 53: the VCO
before the post divider; Quartus reports it divided by pll_vco_div), fOUT 460 MHz, fINPFD 5-325 MHz, fractional PFD
50-160 MHz. Footnotes 59/61 (jitter spec for fractional low-bandwidth PLLs only, not legality): fractional part
0.20-0.80 wants fVCO >= 1200 MHz, 0.05-0.95 wants >= 1000 MHz.

PLLs (3 of 4 fractional PLLs):
- pll_core altera_pll_i (from clk_74a): 80, 40, 40 MHz +90 degrees (6250 ps). No integer solution from 74.25 MHz
  inside the VCO range (tools/pll_calc.py); fractional, subtype General, Quartus chooses the counters. STA's model
  (derive_pll_clocks, post-map): VCO 640.2 MHz as multiply 2207 / divide 256 (STA's rational approximation of
  the fractional M; the PLL's K gives 640.000), C0 = 8, C1 = C2 = 16.
- pll_core altera_pll_sd_i (from clk_74a): the SDRAM clock. No single PLL gives 80 and 40 MHz exactly and an SDRAM
  clock within 96.67 MHz +-0.5% (tools/pll_calc.py searches both post dividers: none). Integer, 96.525 MHz
  (-0.15%). pll_calc's candidate is 74.25 x 13 / 10 (N = 1, VCO 965.25 MHz); Quartus chooses the counters
  (General) and its choice ships. STA's clock model shows 74.25 x 26 / 5 = 386.1 MHz at the VCO phase output and C = 4, the same 96.525 MHz (the
  fitter's counter report needs a completed fit).
- x68k_video_clock's pll_native (from clk_74b): clk_74a's pin reaches only the two bottom fractional PLLs, which
  pll_core takes (first fit: Error 175001, "cannot place 1 fractional PLL", both locations occupied); the
  analogue-pocket-msx2 core feeds its third PLL from clk_74b the same way. Power-up configuration: M = 8, K =
  2660855160, C0 = 8, pll_vco_div 2: 640 MHz after the post divider, 1280 MHz physical, 80 MHz out. Charge pump 20,
  bandwidth 4000 kept from upstream: Quartus 25.1's generator picks exactly these whenever it uses the post divider
  2 (checked at 50 MHz, M = 8 and upstream's M = 12.8); at 74.25 MHz it always picks post divider 1 (M = 8 for 80
  MHz and for each family's frequency), which would put families 0 and 2 below 600 MHz with the reconfiguration
  words (they rewrite M, C0 and K only).

Video words (rtl/pocket/x68k_video_words.svh; M + K/2^32 = upstream's x 50 / 74.25, C and physical VCO kept):

| Family | Upstream M, K (50 MHz) | Pocket M, K (74.25 MHz) | C | Output (MHz) | vs upstream | Physical VCO |
|---|---|---|---|---|---|---|
| 0 | 11, 551123331 | 7, 2120928313 | 8 | 69.551990 | -0.000006 ppm | 1112.832 MHz |
| 1 | 12, 1874158801 | 8, 1609127863 | 16 | 38.863630 | +0.000001 ppm | 1243.636 MHz |
| 2 | 8, 240518169 | 5, 1824999572 | 8 | 50.350000 | +0.000006 ppm | 805.600 MHz |
| 3 | 12, 170864107 | 8, 462128069 | 8 | 75.248640 | -0.000001 ppm | 1203.978 MHz |

Checked by tools/pll_calc.py (run by sim/pocket/run.sh). Mutants: family 0's M word set back to upstream's
0x00020605 fails (106.677 MHz, +533,773 ppm, VCO 1706.8 MHz); family 3's K + 50,000 fails (+1.44 ppm).

STA, Step 4 rule (no exception on the 68000 and DMA paths). No fit exists, so the first STA is post-map (Quartus
estimated delays, no placement or routing: indicative, not sign-off). Worst slack per clock, slow / fast model:

| Clock | Setup | Hold |
|---|---|---|
| 80 MHz (clk_ram) | -8.353 / -2.635 | -1.610 / -1.621 |
| 40 MHz (clk_sys) | -16.921 / -10.008 | -0.107 / -0.072 |
| 96.525 MHz (clk_sd) | 0.815 / 3.280 | 0.049 / -0.371 |
| dram_clk | 2.226 / 2.675 | 3.986 / 3.865 |
| cram1_clk | 1.599 / 2.107 | 4.061 / 3.936 |
| clk_scan (75.249 MHz) | 6.051 / 8.015 | 0.049 / 0.121 |
| clk_74a | 2.750 / 5.093 | 0.049 / 0.121 |
| bridge_spiclk | 10.662 / 12.198 | 0.049 / 0.121 |

From/to the 68000 (setup, slow): -10.455 / -6.645; from/to the DMA: -16.921 / -16.921. The worst 40 MHz path is
DMA63450 actch to its own cst (17 levels through abus, the register decode, regrdat, dbus and DMA_ERROR_EVT); the
worst 80 MHz path is DMA actch to cram_ctrl dq_out (40 to 80 MHz, already under upstream's multicycle 2). The hold
failures are pad inputs (cram0_dq, dram_dq) before the fitter's delay chains. No exception added: the second STA
(Step 4) needs a fitted design, which Task 11 must produce first. Ruling material for then: DMA63450 is clocked by
sysclk with ce = sys_ce, one clock in four in both speeds (x68000_pocket.sv, sys_ce <= &div_sys), so DMA-to-DMA paths
can take a multicycle once an assertion shows no DMA register moves without ce; fx68k cannot take upstream's blanket
multicycle, because in turbo mpu_cep and mpu_cen alternate every clock, so an enPhi1 register feeds an enPhi2 one
in a single 25 ns clock.

## Floppy: accepted differences

Lockstep of `fdu` against upstream's bit-level path (FDCs + diskemu, `sim/fdd/run_lockstep.sh`). Each entry is a
difference in host-visible bytes that the X68000 cannot depend on; `sim/fdd/cmp_lockstep.py` masks exactly the listed
field in exactly the listed case. Bytes are hex: command bytes, then result ST0 ST1 ST2 C H R N.

1. Write ID (Format), result C, H, R, N. Command `4D 00 03 08 74 42`: fdu `00 00 00 00 00 08 03`, upstream
   `00 00 00 00 00 01 03`; after an MT read (difference 9) `4D 05 03 08 74 07`: fdu `05 00 00 0E 00 08 03`,
   upstream `05 00 00 0D 01 01 03`. The uPD72065 datasheet gives the ID bytes of a Format result no meaning; both
   show what the previous command left.
2. Sector not found on a track that has IDs, ST1. Command `45 00 00 00 18 01 18 1B FF` (Write Data, R=0x18 absent):
   fdu `40 04 00 00 00 18 01`, upstream `40 05 00 00 00 18 01`. Datasheet: MA only when no ID field is found at all
   (task 5 ruling); fdu sets ND alone, FDCs sets ND+MA.
3. No matching ID, ST0/ST1. Past the image's last cylinder, command `C6 05 4D 01 03 03 04 1B FF` at cylinder 77:
   fdu `45 05 00 4D 01 03 03`, upstream `C5 00 00 4D 01 03 03`; Read ID `4A 05` there: fdu `45 01 00 00 01 01 03`,
   upstream `C5 00 00 00 01 01 03`. On a formatted track, `45 05 00 01 12 02 14 1B FF` (N=2 matches no ID): fdu
   `45 04 00 00 01 12 02`, upstream `C5 00 00 00 01 12 02`. The datasheet ends a search without a match after the index
   pulses with IC=01 and ND (MA when there is no ID at all). FDCs's 800 ms ready watchdog ends the command first with
   IC=11 (ready changed) although the drive stayed ready; on an empty cylinder upstream's track RAM plays as FM and turns
   too slowly for the index count.
4. Scan (Equal, Low or High) not satisfied, ST0, ST2, the result ID and the DMA byte count. Command `51 00 00 00 18 03 18 1B 01` with data that
   differs from the sector: fdu `00 00 04 00 00 18 03` after 1024 bytes, upstream `40 00 00 00 00 18 03` after 1 byte.
   Datasheet: the sector is compared to its end and SN reports a scan not met; FDCs ends at the first unequal byte with
   IC=01 and no flag (task 5 ruling), its result ID still at the failing sector; fdu's follows the datasheet's table
   (e.g. `51 04 00 01 05 03 05 1B 01`: fdu `04 00 04 01 01 01 03`, upstream `44 00 00 00 01 05 03` after 1 byte).
5. Removed in fix round 4. It was "Read Diagnostic ended at EOT, FDCs reports H=00"; that case is FDCs's MT kept
   from an earlier command (#15): with MT=0, FDCs never gives H=00 on head 1 (227 of 227 in the long seeds).
6. Read Deleted Data, ST2 CM. Command `4C 01 31 00 02 03 02 1B FF` on a normal sector: fdu `01 00 40 32 00 01 03`,
   upstream `01 00 00 32 00 01 03`. Task 5 ruling (datasheet): CM marks the data mark the command does not look for;
   FDCs sets CM on any deleted mark.

7. Read Diagnostic termination, result and DMA bytes. Command `42 00 00 00 07 03 08 1B FF`: fdu reads EOT=8 sectors
   counted from the index (IDs not compared for the count, ND flagged for those that do not match R), upstream
   `40 80 00 01 00 01 03` after 2048 bytes: FDCs stops with EN when its R register reaches EOT. Coordinator ruling:
   fdu's model stands. Masked when upstream ends with EN and its bytes are a prefix of fdu's.
   Ruling (fix round 1): ND is informational in Read Diagnostic, because the datasheet has the command read on past a
   non-matching ID; IC follows the termination rule (TC: 00; EOT without TC: 01 with EN). Scenario `read_track`
   RDTRK_C2H0_R7 `00 04 00 03 00 01 03`. Cost if wrong: a protection check that reads IC after a Read Diagnostic
   would see 00 instead of 40.
   Fix round 5, the same rule for DE/DD (Read Diagnostic over a CRC error or a size mismatch, which it now reads on):
   IC follows the termination rule, 00 under TC. Evidence looked for: the uPD72065 datasheet is not online as text
   (NEC's 1989 Intelligent Peripheral Devices Data Book on bitsavers holds it, scanned); the uPD765A transcription
   says the FDC "continues to read data from the track" on an ID or data CRC error and gives no IC for it; MAME's
   upd765.cpp (read_track_continue, SECTOR_READ) sets ST1 DE and ST2 DD on a data CRC error without ST0_FAIL and
   reads on, and sets ST0_FAIL (with EN) only when EOT is reached without TC (or on a missing data mark): the same
   IC/EN behaviour as fdu. (MAME differs elsewhere: its ND follows only the last sector's ID, fdu's is sticky, and
   its result ID is the command's C, H, R, N unchanged, fdu's the datasheet table's EOT end.) Verify on hardware or
   in the uPD72065 datasheet (in NEC's 1989 Intelligent Peripheral Devices Data Book, a scan on bitsavers, not yet
   read: downloading it needs the owner's go-ahead). Cost if wrong: a protection check that reads IC
   after a Read Diagnostic over a bad sector would see 00 instead of 40. Scenario `d88_read` RDTRK_C0H1
   `04 24 60 01 01 01 02` under TC.
   The masked case (upstream ends with EN, its data a prefix of fdu's) takes fdu's result whole: fdu's ND, DE and DD
   from sectors after FDCs stopped are not checked by the lockstep there; tb_fdu `d88_read` RDTRK_C0H1 and
   RDTRK_C0H1_R10, and `read_track` RDTRK_C2H0_R7 and RDTRK_C10H1_MIXED cover that logic. A bad-CRC ID's C sets no
   WC/BC (fix round 5; RDTRK_C0H1_R10, an ID CRC error holding C=05).
   Fix round 2: Read Diagnostic reads every sector from the index in physical order, whatever its ID holds; ND (and
   WC/BC for its C) when the ID does not compare with the IDR in C, H, R or N. FDCs (es_CRCic) only takes a sector
   whose C, H and N compare and skips the others. Scenario `read_track` RDTRK_C10H1_MIXED: a track formatted with
   sector 3 at C=0B and sector 5 at H=0, `42 04 0A 01 01 03 08` moves 8192 bytes, `04 04 10 0B 01 01 03`. No mask:
   the lockstep's test images and Write ID data hold uniform C/H/N, so the bench never meets such a track.
   Fix round 4: the datasheet's Read a Track text says "If the FDC finds an error in the ID or DATA CRC check bytes, it
   continues to read data from the track" (uPD765A transcription; the command reads "all data fields from index hole
   to EOT"). fdu now flags DE (ID CRC) or DE+DD (data CRC, or a stored sector shorter or longer than the command's
   N) and reads on; it used to end there (data) or skip the sector (ID). Scenario `d88_read` RDTRK_C0H1: odd.d88's
   track with N=1/N=3 sectors, an ID CRC error, a data CRC error and a 300-byte sector, read whole.
8. Scan satisfied before EOT, result and DMA bytes. Command `51 00 00 00 01 03 02 1B 01` with all 0xFF: fdu
   `00 00 08 00 00 01 03` after 1024 bytes, upstream `00 00 08 01 00 01 03` after 2048. Datasheet: the scan ends when
   the condition is met (ruling); FDCs scans on to EOT. fdu's result ID now follows the datasheet's table
   (R+1 here: `00 00 08 00 00 02 03`).
9. MT read starting on head 0, result and DMA bytes. Command `C6 00 02 00 07 03 08 1B FF`: fdu goes on at head 1 R=1
   up to EOT and ends with the datasheet's result ID (EOT on head 1: C+1, H=0, R=01); upstream ends at head 0's EOT
   with `40 80 00 02 01 01 03` and only head 0's bytes (a prefix of fdu's). Fixed in fdu after the task 6 ruling.

10. Upstream defect, MT write across a head's EOT. FDCs (es_CRCd1, FDC/FDCs.vhd around line 2498) applies the
    MT head change (setHD/resHD) when it queues the second CRC byte, while that byte and gap 3 still go out under
    the write gate. The bench logs it (`NOTE head select changed under FDCs's write gate`, seed 21 cmd 60 at
    14.149 s; the bench still fails if the drive select moves under the gate). Effect: the head's EOT sector keeps a
    bad CRC (D88 status B0 after the save) and the CRC low byte and gap bytes land on the other head's track at the
    same angle. Seed 21 `C9 04 38 01 02 03 06` (Write Deleted, MT, C56 H1 R2..6): C56 H1 R6 status B0, C56 H0 R=0x16
    data bytes 995-1008 = `D2 00 4E 4E ...` (fdu: the bytes the host wrote, status 10 and 00). Result: ST0 HD shows the
    flipped head (`00 00 00 39 00 01 03`, fdu `04 00 00 39 00 01 03`); masked (ST0 HD only, MT writes). The real core
    is wired the same, so an X68000 would see those sectors fail later. The bench does not depend on it: it tracks
    the sectors such a write can corrupt (the EOT sector, and the other head's sectors at the same index +-1) and
    rewrites them with a one-sector Write Data ("SCRUB" in the transcripts) before any command reads that track and
    before the end, so the lockstep never compares those sectors. fdu's side of it is checked by the `d88_write_mt`
    scenario of `sim/fdd/run.sh`: an MT Write Data from C2 H0 R7 to head 1's EOT, its result, the image (both
    heads' EOT sectors and every other byte), a read-back of all 10 sectors, and a TC end at head 0's EOT.
11. Scan Low/High condition, ST2 SN/SH. Datasheet: the FDC compares byte by byte and looks for a sector meeting the
    condition; fdu requires every byte to meet it. FDCs decides on the first unequal byte (scancomp), so with mixed
    data fdu reports SN where FDCs reports none. Seed 22 `59 00 00 00 05 03 07 1B 01`: fdu `00 00 04 01 00 01 03`,
    upstream `00 00 00 01 00 01 03`. Masked: Scan Low/High only, fdu ST2 with SN and upstream's the same without
    it, all else equal (fix round 1 narrowed it from any SH/SN difference; the 19 long seeds need no more).

Widened by the round-2 coverage run (same causes, more cases):
- #3 also masks ST2 (FDCs aborts before its MD/CM verdict: seed 7 `66 05 00 01 02 03 06`, fdu `45 04 41`, upstream
  `C5 00 40`) and a failed Read ID's leftover C, H, R, N (seed 11 `4A 04` at cylinder 78: fdu `44 01 00 4E 01 08 03`,
  upstream `C4 00 00 4E 01 01 03`; seed 42 `4A 04` at 77: fdu `44 01 00 4D 00 01 03`, upstream `C4 00 00 4D 01 01 03`).
- #4 also with ST2 CM: in both (seed 13 `51 05 03 01 04 03 04 1B 01`, fdu `05 00 44 04 01 01 03`, upstream
  `45 00 40 03 01 04 03`), or only in fdu's when FDCs aborted before the deleted sector (seed 6
  `5D 01 2B 00 02 03 05 1B 01`, fdu `01 00 44 2C 00 01 03` 4096 bytes, upstream `41 00 00 2B 00 02 03` 1 byte).
- #7 also with ST2 CM (a deleted sector on the track: seed 9 `42 04 00 01 04 03 05`, fdu `04 00 40` 5120 bytes,
  upstream `44 80 40` 2048 bytes).
- #8 also for Scan Low/High met without equality (ST2 SH and SN clear: seed 19 `5D 05 48 01 05 03 07 1B 01`, fdu
  `05 00 00 48 01 06 03` 1024 bytes, upstream `05 00 00 49 01 01 03` 3072 bytes).
- #9 also when head 1 has no R=1 (fdu ends with ND on head 1 after the same bytes: seed 2 `C6 00 00 00 07 03 07`,
  fdu `44 04 00 00 01 01 03`, upstream `40 80 00 00 01 01 03`).
12. Read ID not right after a one-sector read (the bench's Format fallback, or a second Read ID in a row), result R
    and N: the ID under the head depends on each side's rotation phase, which the bench aligns only through the
    preceding one-sector read. Seed 16 `4A 00` after a Read Diagnostic: fdu `00 00 00 05 00 05 03`, upstream
    `00 00 00 05 00 02 01`. Masked: R and N of such a Read ID, with ST0-ST2, C and H equal.

- #8 also when FDCs meets a deleted sector on its way to EOT (its ST2 gains CM): seed 14
  `5D 05 45 01 02 03 08 1B 01`, fdu `05 00 08 45 01 03 03` 1024 bytes, upstream `05 00 48 46 01 01 03` 7168 bytes.
13. D88 status byte of a deleted-mark sector the host never wrote, image only. diskemu rewrites every header of a
    track it saves and gives deleted data status 0x10; fdu leaves the image's byte as it was (test.d88's C5 H0 R5 has
    deleted mark 0x10, status 0x00). Seeds 14 and 16: offset 84984 (C5 H0 R5 status), fdu 00, upstream 10. Not
    visible to the host: both read the sector as deleted data without error. Masked: the status byte of such sectors,
    values 00/10 only, and only for sectors no Write Data, Write Deleted Data or scrub of the run could have reached
    (R..EOT of the track written, and head 1's R=1..EOT for an MT write from head 0). fdu's own deleted-data
    write-back (mark 0x10, status 0x10) is checked by `d88_write_readback`.
14. Wrong cylinder, ST2 WC and BC. Datasheet ST2: WC "is related with the ND bit, and when the contents of C on the
    medium is different from that stored in the IDR, this flag is set"; BC the same "and the contents of C is FF".
    fdu sets WC (and BC) with ND when an ID read during the failed search held another C; FDCs has the WC code but
    it is unreachable (its outer test already requires rxC=C), and it has no BC. Masked: fdu's WC/BC on a transfer
    whose C differs from the cylinder the head is on, with ND in fdu's ST1 and none of the two in upstream's ST2.
    Scenario `wrong_cyl`: `46 00 03 00 01 03 01` on C2: `40 04 10 03 00 01 03`; Write Deleted `49 04 0A 01 11 03 11`
    on a track formatted with C=FF: `44 04 12 0A 01 11 03`.
    Ruling (fix round 1): on a track whose IDs hold several C values the datasheet does not say which ID's C counts;
    fdu flags WC when any ID with a good CRC read during the failed search held another C. On a uniform track every
    reading agrees.
    C=FF in the command register (Read ID of such a track, Read Data with C=FF) works over the whole 0-255 range of
    the ID field: the seek destination is the command's C up to cylinder 85 and 85 above it (it was an integer of
    range 0 to 85, a simulation fatal and undefined in synthesis; FDCs has the same and is left alone). Scenario
    `wrong_cyl`: Read ID `04 00 00 FF 01 ..`, Read Data C=FF R=13 reads the sector (`04 00 00 00 01 01 03`), Read
    Data C=0A on the C=FF track gives BC. The lockstep generator never issues C above 79 and formats IDs with the
    cylinder's own C, so it never drives FDCs there.
    Seek past the emulated head's last cylinder (fix round 3): PCN (Sense Interrupt Status) holds the full 8-bit NCN
    as the datasheet says; the emulated head stops at cylinder 85 internally, which the host never sees: a track past
    the image has no IDs (D88: past the 164-entry track table, which fdu used to read past for cylinders 82-85; XDF/
    DIM: a track starting at or past the image size). Scenario `wrong_cyl`: Seek 90 `20 5A`, Seek 255 `20 FF`, Read ID
    there `40 01 00`; `xdf_seek`: Seek 80 on a 77-cylinder XDF `20 50`, Read ID `40 01 00`, and (fix round 4)
    Read Data and Write Data there `40 05 00` (MA with ND, as the D88 path; they gave ND alone), image unchanged.
15. Read Diagnostic after an MT command, result C, H (and ST0 HD). Read Diagnostic has no MT bit; FDCs keeps the MT of
    the previous command that loaded it, so its EOT result follows the MT table: head 0 `C, H=1, R=01`, head 1
    `C+1, H=0, R=01`. The datasheet (and fdu since fix round 2) give C+1, H unchanged, R=01. Seed 41 cmd 162
    `42 04 07 01 07 03 07` after cmd 160 `C5 ..`: datasheet `04 00 00 08 01 01 03`, FDCs `.. 08 00 01 03`. Masked:
    Read Diagnostic ending at EOT with the last MT-loading command's MT=1, fdu's ID the datasheet's, upstream's the
    MT table's, ST0 equal but for HD, ST1/ST2 and N equal. Scenario `read_track` RDTRK_C2H1_AFTER_MT and
    RDTRK_C2H0_AFTER_MT.
16. Read Diagnostic on a track whose IDs do not compare with the command in C, H or N, or on test.d88's C5 H0
    (N=1 sectors and a data CRC error). The datasheet's Read a Track reads every sector from the index ("FDC reads
    all data fields from index hole to EOT"), flags ND for an ID that does not compare and DE/DD for a CRC error,
    and reads on (fdu, fix rounds 2 and 4); FDCs (es_CRCic) only takes sectors whose C, H and N compare, so it ends
    with ND/MA, its 800 ms watchdog, or EN after other bytes. Seed 10 `42 05 3F 00 04 03 04` (H=0 on head 1): fdu
    `05 04 00 40 00 01 03` 4096 bytes, upstream `C5 00 00 3F 00 04 03` 0 bytes; seed 5 `42 01 05 00 07 03 07` on
    C5 H0: fdu `01 24 60 06 00 01 03` 7168 bytes, upstream `41 80 40 06 00 01 03` 1024 bytes; seed 8
    `42 04 00 01 03 01 03` (N=1 on an N=3 track): fdu `04 24 20 01 01 01 01` 768 bytes. Masked: Read Diagnostic on
    such a track with upstream IC not 00, and fdu's result checked against the rule: ST0 HD/US, IC 00 (TC) or 01
    with EN, ND, ST1 only ND/DE/EN, ST2 only CM/DD/WC/BC, WC exactly when the command's C is not the cylinder's, DE
    with DD, DD exactly when N is not 3 on a uniform track, EOT x 128*2^N bytes, result ID C+1, H, 01, N.
    Post-cap ruling (tightened): the compare rebuilds the track as the run left it (test.d88 from mk_images, then
    every earlier Write ID, Write (Deleted) Data and scrub with the bytes it moved, which the bench now logs as an
    `@W` token) and requires fdu's result to be exactly the rule's on it: IC=00 (the bench's TC lands on the last
    byte), ST1 = ND/DE as predicted, ST2 = CM (a deleted mark in the EOT sectors), DD (a stored size not N's, or a
    data CRC error) and WC (an ID with another C) exactly, and the data byte for byte: the EOT sectors from the index
    in track order, each cut to N's length or followed by its CRC and 0x4E. #7 no longer applies to such tracks.

Not lockstep differences, but differences from one of upstream's two floppy paths (fdu serves both):
- Write protect from MiSTer's read-only flag (`mist_readonly`), accepted, no mask. fdu ORs it into the write protect
  for every image type, D88 included; upstream does so only on its XDF path (diskemu_misterFDC), its D88 path
  (diskemu) takes only the D88 header's protect byte (`wrprot <= haddr(20)`). What software observes: on a D88 image
  the host marks read-only, writes end with NW (ST1 bit 1) and move nothing, where upstream writes. Accepted because
  it models the disk's write-protect tab, it keeps a read-only SD file from being modified, and it is upstream's own
  XDF behaviour. Coverage: tb_fdu `ro_write` (the flag) and `d88_header_wp` (the header byte alone, flag clear: NW,
  ST3 WP, reads unaffected). Evidence: lockstep seeds 61 (ROMASK=2) and 62 (ROMASK=1), first run: every mismatch on
  the read-only drive (seed 61 cmd 3 `4D 05 03 08 74 AE`: fdu `45 02 00 ..` 0 bytes, upstream `05 00 00 ..` 32
  bytes), 0 on the writable one; the seeds were rerun without the flag.
- OPM CT2 force-ready (`opm_ct2` port): upstream forces FDCs's READY from jt51 ct1 on the D88 path only
  (X68K_top `FDC_READYm<=FDC_READYn and not opm_ct2`); its XDF path (fdc_mister) ignores CT2. fdu forces every
  drive ready for every image type, as the X68000's FDD interface does. Scenario `force_ready`.
- FDC reset (`rstn`, the 68000 RESET) against the media reset (`dem_rstn`): as upstream's XDF path, the controller
  reset also returns the emulated heads to cylinder 0 (heademu lives in the controller, as in fdc_mister). On
  upstream's D88 path FDemu keeps its head where it was and only FDCs's PCN returns to 0, so a Read ID issued after a
  RESET instruction and before a Recalibrate reads cylinder 0 on fdu and the old cylinder there. Scenario
  `fdc_reset` (mounted disk kept, controller idle after a reset in the execution phase, read after recalibrate).

Open for the final review: ready-change (polling) interrupts. The datasheet's FDC polls the drives while idle and
raises an interrupt (IC=11) when a ready line changes; FDCs, fdc_mister and fdu raise none. `fdc_reset` asserts it
explicitly: no interrupt after a controller reset, SIS returns 80. Not implemented.

Narrowed in fix round 1 (review of the coverage round): #3 accepts in fdu's ST2 only MD/CM (and WC/BC under #14) and
in upstream's only CM; #4 requires fdu's ST1 clear; #5 requires fdu's result ID to be the datasheet's EOT end (C+1,
R=01); #11 as above; #13 as above. fdu's results that #4 and #7 take whole are checked by `sim/fdd/run.sh`:
`scan_equal` SCAN_MISS `00 00 04 03 00 01 03` (1024 bytes compared), `read_track` RDTRK_C2H0_R7
`00 04 00 03 00 01 03` (fdu now flags ND in Read Track when a sector's ID does not compare, as the datasheet says;
FDCs ignores R there).

Closed, a bench artifact and not a difference: "upstream data corruption" (single bytes near a sector's end, bytes
1008-1014, turned 0x4E in upstream's track RAM; later reads ended with DE/DD and the written-back image carried status
B0). FDCs raises the interrupt of a write when it hands the last gap byte to its modulator, one byte time (16 us in MFM
2HD) before its write gate goes off, and FDemu addresses the track RAM with the drive select and the head select as
they are at each write. The bench's host read the seven result bytes and moved on in 8.4 us, so that last 0x4E went to
the track at the same position on the other drive (next command on the other drive) or the other head (next command's
HD bit). Trace, seed 1 command 3 (`49 00 00 00 07 03 07`, then a command on drive 1): interrupt at 330841.8 us, drive
select moved at 330850.2 us, write of 0x064E at 330857.5 us to unit 1 track 0 position 8358 (the positions before it
went to unit 0), write gate off at 330857.8 us. A 10 MHz 68000 cannot get there: 4.4 us for the exception, more than
16 us for seven result bytes. The bench's host now waits 100 us after an interrupt (`THOST` in `tb_lockstep.vhd`), and
the bench stops with a failure if a select ever moves under the write gate. The same holds on the real core and on a
real drive, for a host that fast; nothing in fdu changes.

## Open measurements

- GVRAM CPU wait (sim/mem, 260 lines, SDRAM 10.34 ns, commit 7aa0ff6 + this change): n260 (10 MHz) max 21.90 us, mean 0.302 us; t260 (turbo 20 MHz) max 22.15 us, mean 0.420 us. No threshold; comparison with upstream is M2.
- GVRAM CPU wait at the shipped SDRAM clock (sim/mem, SDRAM 10.360 ns = 96.525 MHz, Task 10): n260 max 19.70 us, mean 0.330 us; t260 max 22.75 us, mean 0.449 us; n40 19.70 / 0.367; t40 22.75 / 0.484; t80 22.75 / 0.479. All PASS, 0 data errors, 0 missed deadlines.

## F66: joystick type "Auto" and "Arcade fill" (2026-12-09, built on F65, uncommitted)

- `rtl/pocket/x68_pad_auto.sv`: "Auto" (default) answers as the Mega Drive 3-button pad while the port's strobe was
  high within 63 frames, else as the 2-button joystick. Bench
  `tb_pad_auto` (402,330 checks), seven mutants killed. MAME: SF2 raises the strobe, Phalanx never does.
- "Arcade fill" (default "Video mode"): in the 15 kHz, 512-dot, non-interlaced mode with a 384 x 224 window,
  `mister_sync` sends the window; scaler slot 3 is 384 x 224 instead of 768 x 256. Bench `sim/video/run_crop.sh` (11 modes), seven mutants killed;
  `run_stretch.sh` still matches upstream.
- Fit, Debug / release (seed 2): 16,556 / 15,628 ALMs (F65: 16,571 / 15,711), 157 M10K, 10 DSP; setup +0.682 /
  +0.682 ns, hold +0.104 / 0.000 ns (release hold met with no margin, on general[1] divclk). fit_floor PASS.
  check_map: 58 checks, 1 failure, `tv_burst` `cram_a[20]` stuck at GND, present since F62 at least (F62, F64 maps).
- Packages `dist/uniplexed.MillieX68000_0.5.1.zip` and `...Debug_0.5.1.zip`; the 2026-12-07 0.5.1 packages are in
  `build/dist-2026-12-07/`. Not yet on hardware.

## F67: joystick type "Auto" withdrawn (2026-12-09, built on F66, uncommitted)

- On the Pocket, Street Fighter II' with Auto fired attacks on Up and Down: the game reads the Mega Drive 6-button
  sequence and the 3-button answer put the D-pad where it expects X, Y and Z. A MAME census with disk changes and button
  presses (`tools/mame/census.py --play`, 613 of 651 titles ran) found 30 titles that drive the strobe, most for the
  CyberStick, the Libble Rabble pad or the double D-pad. `x68_pad_auto.sv`, its bench and mutant are removed; 2 Button
  is the default again and the manuals list the type those games want. "Arcade fill" stays.
- Fit, Debug / release (seed 2): 16,548 / 15,768 ALMs, 157 M10K; setup +0.682 / +0.682 ns, hold +0.097 / +0.079 ns
  (fast 0 C corner). The first Debug run hit Quartus's internal error in `opt_op_add.cpp` again; a rerun with no change
  built. fit_floor PASS. check_map: 58 checks, the same 1 failure as F66 (`tv_burst` `cram_a[20]`). Mutants: all 20
  caught.
- Packages `dist/uniplexed.MillieX68000_0.5.1.zip` and `...Debug_0.5.1.zip`; the F66 ones are in `build/dist-f66/`.
- Repackaged with the same bitstreams: "Floppy speed" is no longer persisted, so the core starts at Turbo drives every
  time (a "Real" saved under 0.1.0 had slowed the owner's card). The first F67 packages are in `build/dist-f67a/`.

## F68: joystick turbo and the grouped menu (2026-12-09, built on F67)

- Deliberate difference from upstream: the "2 Turbo" joystick type and its free-running repeat counters
  (`scan_counter`, `joyrept_0/1`) are removed. `rtl/pocket/x68_turbo.sv` takes their place, one per pad after the swap:
  while the chosen key (L or R) is held, the fire buttons of the selected pad type pulse at 10, 15 or 30 per second
  (3, 2 or 1 frames pressed, the same released), flipping at the end of VBlank and starting pressed on any new press.
  It gates A and B on 2 Button, A, B and Y (C) on MegaDrive 3, and Start and Select, the two buttons, on Double-DPad.
  Magical 6, Capcom 6 and CyberStick use L and R as buttons and pass through. The software sees the same thing a pad with a rapid-fire
  switch would send. The old type 1 ("2 Turbo") now answers as 2 Button.
- Menu: "Turbo" (status[52:50]) is one list, Off by default. Keyboard layout and Joystick swap merge into
  "Keyboard / pad swap"; Joy1 and Joy2 type get new ids, so settings saved by 0.5.0 return to their defaults once.
  "Save FDD changes" and the unused action bits 9, 10, 13 and 14 are dropped from `x68_apf.sv`.
- Benches: `tb_turbo` checks both pads every clock against an independent model (2,546,682 checks) and measures the
  rate of each option; `tb_apf` covers the new status map. Six turbo mutants are added to `sim/mutants.sh`.
- Fit, Debug / release (seed 2): 16,536 / 15,651 ALMs, 157 M10K; setup +0.682 / +0.682 ns, hold +0.088 / +0.077 ns.
  The two turbo units take about 8 ALMs each; removing the old counters and action bits paid for them (release
  117 ALMs under F67). fit_floor PASS. check_map: 58 checks, the same 1 failure as F66 (`tv_burst` `cram_a[20]`).
  Pocket benches PASS; mutants: all 26 caught.
- Packages `dist/uniplexed.MillieX68000_0.5.1.zip` and `...Debug_0.5.1.zip`; the F67 ones are in `build/dist-f67b/`.
- Repackaged 2026-12-12 with the same bitstreams: `updaters.json` names the games plugin. The first F68 packages are in
  `build/dist-f68a/`.
- Fault found on the Pocket (2026-12-12): the core started at "Real". A list's `defaultval` is the index of the option,
  not its value: Analogue's sample has `defaultval` 2 on a list whose values are 0x0000 to 0x0300. "Floppy speed" had 0,
  meant as the value of "Turbo drives", and the first option was "Real". So it started at "Real" whenever no choice
  was restored, in every package since F52 and in the published 0.5.0. F67's explanation, a "Real" saved under 0.1.0, was
  wrong, and not saving the item made the fault appear at every start.
- Fix, menu only: "Turbo drives" is the first option and "Real" the last. `tools/package.py` now stops unless every
  list's default is its first option, with value 0. Same bitstreams; the packages with the fault are in
  `build/dist-f68b/`.
- On the Pocket (2026-12-12, owner's report): the turbo repeats in Street Fighter II', the floppies start at Turbo
  drives, and the saved CPU speed and Visible memory survive the update.
