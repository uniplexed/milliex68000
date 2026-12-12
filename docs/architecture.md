# How the core is built

MillieX68000 is a port of the X68000 core of the MiSTer project, Puu-san's FPGA X68000 as MiSTer carries it. The
upstream repository is the submodule `upstream/X68000_MiSTer`, pinned at commit `4ed1454`, and most of the machine is
compiled straight from it: the 68000 (fx68k), the CRTC and video controller, the sprite and background engine, the
palette, the MFP, the SCC, the I/O and interrupt controllers, the ADPCM, the CyberStick interface and the memory map.
This project adds the layer that puts that machine on the Pocket, and replaces a few upstream blocks with smaller ones
that the X68000's software cannot tell apart from the originals.

![The parts of MillieX68000 and what passes between them](img/parts.svg)

The Pocket reads the files and shows the menu; the loader turns each menu item into a register and passes disk sectors
to the drives. The floppy controller, the hard disks and the disk change form the drives. The X68000 itself is
upstream's machine, and its memories sit on the Pocket's chips, each with its own controller.

The user manual is in [manual.md](manual.md). The fit numbers of every build are in [fit-log.md](fit-log.md), and the
hardware tests in [hw-tests.md](hw-tests.md).

## How it got here

The first step was to compile upstream unchanged for the Pocket's FPGA, a Cyclone V 5CEBA4F23C8 with 18,480 ALMs. It
needed 28,729 ALMs, 155% of the chip. MiSTer's own fit of the same RTL is the same size; MiSTer's FPGA is just larger.
The largest blocks were the memory controller (5,117 ALMs), the DMA controller (4,332), the floppy side in three engines
(the D88 disk emulator 2,491, the bit-level FDC 1,642 and the XDF FDC 1,309), fx68k (1,929), MiSTer's framework
(hps_io 1,209), the YM2151 (jt51, 1,084) and the MIDI board (841).

The rule for every saving was that the X68000's software must see no difference, so the work went block by block,
looking at what the software can observe and building the cheapest hardware that gives the same answers:

| Upstream block | What replaced it | Why the software sees no difference |
|---|---|---|
| MiSTer's framework, scaler and DDR3 | The Pocket layer below | It is the host side, outside the X68000 |
| Memory controller for MiSTer's SDRAM and DDR3, with a CPU cache | `rtl/mem`: main RAM on one PSRAM, graphics RAM on the SDRAM, text RAM on the other PSRAM in burst mode, no cache | Same data at the same addresses. The timing differs: the CPU sometimes waits a little longer for video memory |
| HD63450 DMA with four copies of the channel engine | `rtl/dma`: one engine shared by the four channels | The real chip serves one channel at a time, and the arbiter is upstream's |
| Three floppy engines: bit-level uPD72065, D88 raw-track builder, XDF FDC | `rtl/fdd/fdu`: one sector-level uPD72065 for D88 and XDF/DIM/HDM | The software talks to the FDC in sectors, never in raw MFM bits |
| jt51 (YM2151) | The same jt51 with ten size patches (`rtl/jt51/patches`) | Same samples, clock for clock |
| YM3802 MIDI board | Left out, as MiSTer's default "MIDI Board: Off" | The Pocket has no MIDI port |
| Video, RTC, raster copy | Upstream copies with shared adders and one fix (`rtl/video`, `rtl/rtc`) | Same pixels and times; the raster copy fix stops it losing requests |

The DMA, floppy, SASI, jt51, video and RTC blocks each have a bench in `sim/` that runs them in lockstep with upstream's
and compares every output the rest of the machine uses, every clock, over random and scripted scenarios. The memory
bench checks the controllers against models of the chips that enforce their datasheet timing. A bench must also catch deliberate bugs (mutants) to
count: `sim/mutants.sh` plants them and expects each bench to fail. Where the new block differs from upstream on purpose,
because upstream disagrees with the chip's datasheet, the difference is listed in [fit-log.md](fit-log.md) with its
reason.

The first integrated build needed 19,241 ALMs, still over the chip. The first build that fitted used 17,644. Release
0.5.0 used 15,446 ALMs, and 0.5.1 uses 15,651, 85% of the chip, with timing met at the slowest speed grade. The first package for the Pocket was
built on 2026-11-22, Street Fighter II played on it the next day, and from there each fix was tested on the hardware
before it went in.

## The Pocket layer

The Pocket has no MiSTer framework. It has its own: the APF bridge, which reads files from the SD card on request,
writes the menu settings into registers, and takes a video stream and an audio stream. The project's own blocks connect
the machine to it, in `rtl/pocket`, `rtl/mem` and `rtl/top`:

| Block | What it does |
|---|---|
| `x68000_pocket.sv`, `core_top.v` | The top: upstream's `X68000.sv` with MiSTer's ports replaced by the Pocket's |
| `x68_media.sv` | Disk images, read and written 512 bytes at a time through the bridge, and `boot.rom` at start. After openfpga-AtariST's media engine |
| `x68_disk_swap.sv` | The automatic disk change: when a game ejects a disk and waits, it puts in the game's next disk |
| `x68_sram_slot.sv` | The battery SRAM as the Pocket's save file, `sram.sav`, loaded at start and written at Quit |
| `x68_apf.sv` | Menu settings, reset and the real-time clock from the Pocket |
| `x68_input.sv`, `x68_osk.sv` | Pads, the pad as a mouse, the on-screen keyboard, and the Dock's keyboard and mouse as the X68000's own |
| `x68_video_out.sv`, `x68k_video_clock.sv` | Video to the Pocket's screen; the dot clock is reprogrammed for each X68000 screen mode |
| `audio_resample.sv` | The 62.5 kHz mix low-passed to 48 kHz |
| `audio_i2s.sv` | Sound to the Pocket |
| `x68_pocket_mem.sv` and the controllers in `rtl/mem` | The machine's memory on the Pocket's two PSRAMs and its SDRAM |

## Where to look in the source

- `upstream/X68000_MiSTer`: the machine as upstream has it. Nothing in the submodule is edited.
- `rtl/top/X68K_top.vhd`: upstream's top level with the Pocket's memories and the new blocks wired in; each change is
  marked `POCKET`.
- `rtl/dma`, `rtl/fdd`, `rtl/mem`: the rewritten blocks.
- `rtl/video`, `rtl/rtc`, `rtl/disk`: upstream copies with small changes, each marked `POCKET`.
- `rtl/jt51/patches`: the jt51 patches, applied by `tools/jt51_patch.py` at build time.
- `rtl/pocket`: the Pocket layer. `rtl/apf` is Analogue's core template.
- `sim/`: the benches; each `run.sh` prints PASS or FAIL.
- `synth/x68000_core.qsf`: the list of every file the build compiles, upstream's and this project's.
