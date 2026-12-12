# Memory on the Analogue Pocket

How MillieX68000 uses the Pocket's memories, and the timing behind it. `rtl/mem/x68_pocket_mem.sv` decides which chip
answers each address.

![Which chip of the Pocket holds each of the X68000's memories](memory-layout.svg)

![The X68000's parts and the Pocket memories they use](memory-components.svg)

## The chips

| Name | Part | Size | Bus | Controller | Clock |
|---|---|---|---|---|---|
| PSRAM 0 | AS1C8M16PL-70BIN, run asynchronously | 16 MB, two 4M x 16 dies | 16 bits, address multiplexed on DQ | `rtl/mem/cram_ctrl.sv` | 80 MHz |
| PSRAM 1 | AS1C8M16PL-70BIN, in synchronous bursts | 16 MB, two 4M x 16 dies | 16 bits, address multiplexed on DQ | `rtl/mem/cram_burst.sv`, under `tv_burst.sv` | 80 MHz |
| SDRAM | AS4C32M16MSA-6BIN, CL3 | 64 MB | 16 bits, open row, one word per clock | `rtl/mem/sdram_fp.sv`, under `gv_sdram.sv` | 96.525 MHz |
| SRAM | AS6C2016-55BIN | 256 KB | 16 bits, asynchronous | Not used | |
| M10K | Cyclone V 5CEBA4F23C8 block RAM | 308 blocks, of which the build allows 292 | | | |

The 80 MHz clock and the machine's 40 MHz come from one PLL, so a crossing between the two needs no synchroniser. The
SDRAM's clock comes from a PLL of its own, and everything that crosses to it is synchronised in `gv_sdram.sv`.

## Where each memory is

| X68000 address | Memory | Where |
|---|---|---|
| `$000000`-`$BFFFFF` | Main RAM, 12 MB | PSRAM 0 |
| `$C00000`-`$DFFFFF` | Graphics RAM, 512 KB | SDRAM |
| `$E00000`-`$E7FFFF` | Text RAM, 512 KB | PSRAM 1 |
| `$E82000`-`$E823FF` | Palettes | M10K |
| `$EB0000`-`$EBFFFF` | Sprites and background | M10K |
| `$ED0000`-`$ED3FFF` | Battery SRAM, 16 KB | M10K |
| `$F00000`-`$FBFFFF` | Character ROM | PSRAM 0 |
| `$FE0000`-`$FFFFFF` | IPL ROM | PSRAM 0 |

The two ROMs are `boot.rom`, 1 MB, copied to PSRAM 0 when the core starts. The floppy controller's track and block
buffers are also on the SDRAM, outside the X68000's map.

## Why each thing is where it is

- The 68000 and the DMA run from main RAM, so PSRAM 0 is theirs alone. No other part of the machine reads it, and its
  time to answer is fixed.
- Graphics RAM feeds up to eight line streams, and the worst screen mode needs about 0.85 words per clock. Only the SDRAM
  with a row kept open gives that.
- A raster copy moves 2,048 words of text RAM in about one scanline. Read one word at a time, a PSRAM takes about 9
  clocks a word, which is too slow. In bursts it gives one word per clock.
- Sprites, palettes and the battery SRAM are read on every dot or by two sides at once, and they fit in M10K.

There is no CPU cache. MiSTer's core has one in its memory controller; here main RAM has a chip of its own.

## Who gets each chip

Fixed priority, highest first.

| Chip | Order |
|---|---|
| PSRAM 0 | 68000, DMA and the loader of `boot.rom`, which share one bus |
| SDRAM | Refresh, CPU, graphics clear, graphics line fills, floppy track buffer, floppy blocks |
| PSRAM 1 | CPU, text line fills, raster copy |

On both video chips a CPU write goes into a queue of 16 and the 68000 does not wait for it. A read waits until the queue is
empty.

On the SDRAM the CPU can stop a video burst after 32 words, but only while the rest of the line still fits in the
scanline (`LINE_CLKS`, 2,950 clocks). Past that point the CPU waits for the video. On PSRAM 1 a line fill stops for the
CPU after 16 words and then goes on where it was; a raster copy's burst is not stopped.

## CPU waits

From main RAM there are none, at 10 MHz or with the turbo. The access starts straight from the 68000's address strobe,
and the word arrives 100 ns later. The turbo 68000 takes it at 125 ns, the original speed at 250 ns.

A read of graphics RAM can wait. Simulated by `sim/mem` with all the video streams running, over 260 lines:

| CPU | Mean wait | Longest wait |
|---|---|---|
| Original, 10 MHz | 0.33 µs | 19.7 µs |
| Turbo, 20 MHz | 0.45 µs | 22.8 µs |

The longest waits happen when a read arrives and the video has no time left in its line. No line fill was late in those
runs.

## PSRAM 0 timing

`RD_WAIT` is the number of 80 MHz clocks from the fall of CE# and ADV# to the clock that samples a read. It is 7, and
`WR_WAIT`, the clocks WE# stays low, is 5.

| Edge | Read | Write |
|---|---|---|
| E0 | CE#, ADV#, UB#, LB# low, address on A and DQ | The same |
| E1 | ADV# high | WE# low |
| E2 | DQ released | ADV# high |
| E3 | OE# low | Data on DQ |
| E6 | | CE#, WE# high |
| E7 | Data sampled, CE#, OE# high | |

A read must leave the chip its 70 ns plus 11.22 ns of pads and board flight, 81.22 ns in all. Of those, 0.8 ns for the
board are assumed. Seven clocks are 87.5 ns, so 6.28 ns are spare. A write needs 70 ns plus 2 ns of pad skew and gets 75 ns.

## PSRAM 1 timing

The chip runs with a fixed latency of code 4 (configuration register `0x641F`), at 80 MHz against the 83 MHz its slowest
grade allows. A burst stays inside one row of 128 words.

The chip takes its clock 8.594 ns after the FPGA's. That delay puts each word in the middle of the FPGA's sampling window, both at
the slow, hot corner of the FPGA and at the fast, cold one. With half a period of delay, 6.25 ns, the window is missed.

The controller writes the configuration twice, first asynchronously and then with the clock running. The chips keep the
registers of whichever core ran before until the Pocket is switched off, so the core cannot know which form they expect.

## SDRAM timing

`sdram_fp.sv` opens a row and then gives one command per clock, up to a whole row of 1,024 words.

| Parameter | Clocks at 96.525 MHz |
|---|---|
| CAS latency | 3 |
| Row to column, precharge, write recovery | 2 each |
| Row active, at least | 5 |
| Refresh | 8, at least every 740 |

A read-modify-write, which the X68000 uses to write some bits of a word, takes one opening of the row: 11 clocks instead
of 16.

## Block RAM

Release 0.5.1 uses 157 M10K blocks:

| What | Blocks |
|---|---|
| Sprite and background memory, their line buffers and registers | 61 |
| Battery SRAM | 16 |
| Line and block buffers of the SDRAM | 12 |
| Palettes | 12 |
| YM2151 | 12 |
| Audio resampler | 10 |
| Disk buffers and the SxSI driver's ROM | 13 |
| 68000 microcode | 6 |
| Final line buffers of the picture | 4 |
| Keyboard, pads, on-screen keyboard, loader and bridge | 11 |

## Saves

| What | Where it lives | On the SD card |
|---|---|---|
| Battery SRAM, 16 KB | M10K, with a second port for the Pocket | `Saves/x68000/common/sram.sav`, written on Quit |
| Floppy and hard disk writes | The disk image itself | Written back while the machine runs, 512 bytes at a time |

## Checking it

`python sim/mem/run.py <config>` runs the controllers against models of the chips that enforce their data sheets.
`n260` is the original CPU speed over 260 lines and `t260` the turbo. A trailing `f` uses the pin delays of the fast corner, and a trailing `s` starts
PSRAM 1 as another core may have left it. A run passes only with no wrong word and no late line. `sim/mutants.sh` plants
faults in these controllers, the clock delay among them, and expects each one to be caught.

---

MillieX68000 is free. If it is useful to you, [donate with PayPal](https://www.paypal.com/donate/?hosted_button_id=A72RAVHX98628).
