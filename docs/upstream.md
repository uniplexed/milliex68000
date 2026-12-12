# Upstream changes and this project's own code

What MillieX68000 takes from other projects, what it changes in it, and what it writes itself. Credits and licences are in
[THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md). Update this page in the same commit as any upstream port, pin change
or new block of own code.

## Pins

Last checked on 2026-12-12. `python tools/check_upstream.py` lists what upstream has committed since the pin and marks the
files this core changes.

| Upstream | Pinned at | Latest upstream at that check |
|---|---|---|
| [X68000_MiSTer](https://github.com/MiSTer-devel/X68000_MiSTer) (submodule) | `4ed1454` | same |
| jt51 (X68000_MiSTer's copy) | X68000_MiSTer's | not checked |
| Analogue's core template, in `rtl/apf` | v1.3.0 | not checked |

## Ported from other projects

| Source | What it does here | Checked with | First release |
|---|---|---|---|
| X68000-Pocket (Frazilpop): watchdog in `rtl/apf/core_bridge_cmd.v`, unchanged | A game picked from the list starts: a file command the Pocket never finishes is sent again | Pocket | 0.5.0 |
| X68000-Pocket `ae774da`: drain state in `rtl/video/rastercopy.vhd` | A raster copy stopped halfway loses no request | `sim/rcpy` | 0.5.0 |
| openfpga-AtariST: `osk.sv` | The on-screen keyboard, with the X68000's keys | `sim/pocket`, Pocket | 0.5.0 |
| MiSTer's `ps2_device` | Keyboard and mouse for the X68000's own controllers | `sim/pocket` | 0.5.0 |

## Looked at and not taken

| Upstream part | Why not |
|---|---|
| MIDI board (YM3802) | 841 ALMs, and the Pocket has no MIDI port. MiSTer's own default is "MIDI Board: Off" |
| IKAOPM, the second YM2151 | One sound chip is enough. The patched jt51 is smaller, 767 ALMs against 824 |
| CPU cache | Main RAM has a chip of its own here, with no wait states |
| "2 Turbo" joystick type | Replaced in 0.5.1 by the Turbo menu item, which works with more pad types |

## Upstream files this project edits

Everything else from X68000_MiSTer is compiled unmodified from the submodule. In the copies, edits are tagged `POCKET`.

| File here | From | What changed |
|---|---|---|
| `rtl/top/X68K_top.vhd` | `rtl/X68K_top.vhd` | The Pocket's memories and the rewritten blocks wired in |
| `rtl/top/x68000_pocket.sv` | `X68000.sv` | MiSTer's framework replaced by the Pocket layer |
| `rtl/disk/diskemu.vhd` | `rtl/diskemu/diskemu.vhd` | Only the hard disks and the SRAM are left; the D88 path is in `rtl/fdd`. A sector written to a SASI disk is saved |
| `rtl/rtc/rp5c15.vhd` | `rtl/rtc/rp5c15.vhd` | The 16 Hz phase without a divider |
| `rtl/video/spritec.vhd`, `vc_compositor.vhd`, `vidcont.vhd` | `rtl/SPRITE`, `rtl/VIDEO` | Shared adders and registers for timing; same pixels |
| `rtl/video/mister_sync.sv`, `x68k_native_crtc.sv` | `rtl/VIDEO` | Screen modes faster than the Pocket's screen get extra blank lines, and the Arcade fill window |
| `rtl/video/rastercopy.vhd` | `rtl/rastercopy.vhd` | The drain state above |
| `rtl/pocket/x68k_video_clock.sv`, `pll_native.v` | `rtl/VIDEO` | PLL settings for the Pocket's 74.25 MHz reference; `tools/pll_calc.py` checks each clock against upstream's |
| `rtl/jt51/patches` | jt51 | Ten patches that make it smaller, applied by `tools/jt51_patch.py`. `sim/jt51` compares it with the original, clock for clock |

## Ported by rewriting

Each one runs in lockstep with upstream's block in its bench. Where it differs on purpose, [fit-log.md](fit-log.md) has the
difference and the data sheet it follows.

| File here | Replaces |
|---|---|
| `rtl/dma` | The HD63450 DMA: one engine shared by the four channels, which the real chip never serves at once |
| `rtl/fdd` | The bit-level uPD72065, the D88 track builder and the XDF controller: one uPD72065 at sector level |
| `rtl/mem` | The memory controller for MiSTer's SDRAM and DDR3, see [memory.md](memory.md) |

## Own code

| Area | Files |
|---|---|
| Pocket layer | `rtl/pocket/`: disk images, automatic disk change, SRAM save, settings, pads and turbo, video and audio out |
| Audio | `rtl/pocket/audio_resample.sv`: 62.5 kHz to 48 kHz, 96 phases |
| Tools | `tools/`: build and packaging, game list, MAME census, icon, diagrams and menu picture |
| Game list plugin | [milliex68000-games-plugin](https://github.com/uniplexed/milliex68000-games-plugin), a repository of its own |
| Test benches | `sim/` |
