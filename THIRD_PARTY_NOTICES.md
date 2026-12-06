# Third-party notices

MillieX68000, the Sharp X68000 core for the Analogue Pocket, builds on the work of the following authors.

| Component | Author(s) | Use |
|-----------|-----------|-----|
| X68000 core (`X68000_MiSTer` RTL) | Puu-san (the original FPGA X68000) | Base RTL, pinned as the submodule `upstream/X68000_MiSTer`. Its `LICENSE` is the text of the GPL, version 3 |
| MiSTer port | Sorgelig, Wark, Jamie Blanks, odiaboeeu, Marc Roy, Jamie Dickson, albconde and the other contributors of `X68000_MiSTer` | Base RTL, in the same submodule. Most files are built from it unchanged. The ones this core changes are copies under `rtl/` (`X68K_top.vhd`, `diskemu.vhd`, `rp5c15.vhd`, `rastercopy.vhd`, `spritec.vhd`, `mister_sync.sv`, `x68k_native_crtc.sv` and others), each change tagged `POCKET`. Two blocks are rewritten from upstream's to fit the Pocket: the DMA controller (`rtl/dma/`, one transfer engine shared by the four channels) and the floppy subsystem (`rtl/fdd/`, sector level in place of upstream's FDC, FD emulator and D88 track builder), each checked against upstream's behaviour in its bench under `sim/` |
| fx68k | Jorge Cwik | The 68000 CPU, unchanged from the submodule. The submodule's `rtl/FX68K/fx68k.txt` gives the licence: GPL version 3 or any later version |
| jt51 | jotego | The YM2151 sound chip, from the submodule, GPL version 3 or later. `tools/jt51_patch.py` applies the patches in `rtl/jt51/patches/`, which make it smaller; `sim/jt51` runs it in lockstep with the unpatched jt51 |
| XE-1AP / CyberStick module (`xe1ap.v`) | David Shadoff | The analog joystick protocol of the CyberStick and XE-1AP, unchanged from the submodule |
| X68000-Pocket | Frazilpop | GPL-3.0. Taken unchanged: the watchdog on the target commands in `rtl/apf/core_bridge_cmd.v`. Followed: the automatic disk change rule (`rtl/pocket/x68_disk_swap.sv`), the game list's instance format and disk offsets (`tools/make_instances.py`), the raster copy drain state (`rtl/video/rastercopy.vhd`, their `ae774da`), the one-word-ahead read of the SRAM save slot (`rtl/pocket/x68_sram_slot.sv`) and the blank lines added under a short frame (`rtl/video/mister_sync.sv`) |
| NeoMillie | uniplexed (this project's author) | GPL-3.0. The Pocket memory controllers (`rtl/mem/cram_ctrl.sv`, `sdram_fp.sv`, derived from Sorgelig's `sdram.sv`), the settings and loader pattern (`rtl/pocket/x68_apf.sv`), the scaler sideband (`rtl/pocket/x68_video_out.sv`), `rtl/pocket/audio_i2s.sv`, `tools/package.py` and `tools/pll_calc.py`. NeoMillie's PSRAM timing and memory layout follow Mazamars312's Neo Geo Overdrive for Pocket, as NeoMillie's own notices say |
| openfpga-AtariST | defgenx | GPL-3.0. The on-screen keyboard (`rtl/pocket/x68_osk.sv`) comes from its `osk.sv`, and `rtl/pocket/x68_video_out.sv` follows the sideband of its `st_video.sv` |
| `ps2_device` of MiSTer's `hps_io.sv` | Till Harbaum, Alexey Melnikov | GPL-3.0-or-later. Built unchanged but for a smaller FIFO into `rtl/pocket/x68_input.sv`, which feeds the X68000's keyboard and mouse controllers. The Dock keyboard and mouse decoding and the pad mouse there follow `core_top.v` and `hid_ps2.sv` of openfpga-AtariST (defgenx, GPL-3.0) |
| font8x8_basic | Daniel Hepper, after Marcel Sondaar's font | Public domain. The on-screen keyboard's font, `rtl/pocket/osk_font.hex` |
| APF framework, core template v1.3.0 (`rtl/apf/*.v`; the port list, tie-offs and host command wiring of `rtl/top/core_top.v`) | Analogue | Used under Analogue's own EULA, which the headers of the template's `src/fpga/apf/*.v` name. `rtl/apf/README.md` and the header of `rtl/top/core_top.v` say which parts are the template's |
| Quartus megafunctions (`altsyncram`, `altera_pll`, `altddio_out` and the files the MegaWizard wrote) | Intel (Altera) | Instantiated by the RTL and synthesised by Quartus Prime Lite |
| MAME | the MAME team | Not built into the core. `tools/mame/` drives a separately installed MAME to compare video behaviour |

No ROM, BIOS or disk image is part of this project. `boot.rom` (the IPL and character ROM) and every disk image come
from the user.
