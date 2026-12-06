<p align="center"><img src="docs/logo/milliex68000.svg" alt="Millie, the MillieX68000 logo" width="160"></p>

# MillieX68000

<p align="center"><a href="https://www.paypal.com/donate/?hosted_button_id=A72RAVHX98628"><img src="https://img.shields.io/badge/Donate-PayPal-00457C?style=for-the-badge&logo=paypal&logoColor=white" alt="Donate with PayPal"></a></p>

<p align="center"><b>MillieX68000 is free.</b> If it is useful to you, <a href="#supporting-the-project">a donation</a> helps keep it going.</p>

MillieX68000 is an FPGA core for the Analogue Pocket that runs the Sharp X68000 home computer.

Sharp sold the X68000 in Japan from 1987. It had a 68000 CPU at 10 MHz, hardware sprites and scrolling backgrounds over
up to four graphics screens, Yamaha's YM2151 FM chip with an ADPCM voice, and floppy drives that took 1.2 MB disks.
Arcade companies ported many of their games to it, so its library has versions of Gradius, Street Fighter II,
Salamander and Parodius close to the arcade boards, next to games written for it alone. It ran Human68k, Sharp's own
disk operating system, and its software counts on a full keyboard, a mouse and often a hard disk.

The core recreates the machine's chips in logic: the 68000, the CRTC and video controller with the text,
graphics, sprite and background layers, the YM2151 and the MSM6258 ADPCM, the HD63450 DMA controller, the MFP, the
floppy controller with two drives, the SASI hard disk interface, the battery SRAM and the clock. The X68000's software
runs on it as on the real computer, from its own disk images. The machine's ROM is not part of the core: you supply it
as `boot.rom`.

It is a port of the X68000 RTL of the MiSTer project, Puu-san's FPGA X68000. Most of the machine is compiled unchanged
from it, with a new hardware layer for the Pocket. Unchanged, it needs about one and a half times the logic the
Pocket's FPGA has, so the DMA controller, the floppy drives and the memory system were rewritten smaller, and the sound chip is
patched to use less logic, each checked against the original in simulation. How that was done is in
[How it is built](#how-it-is-built).

The logic saved there pays for the parts of the X68000 that floppy games alone do not use:

- Hard disk images, SASI `.hdf` and SxSI `.hds`. Human68k installs on one, boots from it and keeps its files.
- D88 floppy images, as well as `.xdf`, `.dim` and `.hdm`.
- The pad as the X68000 mouse. SimCity and After Burner were tested this way.
- An on-screen keyboard you type on with the pad, for games and programs that ask for text or keys.
- A keyboard and mouse on the Dock, which the X68000 sees as its own (not yet tried on a Pocket).
- A turbo CPU of about 20 MHz. The original 10 MHz stays one setting away.

The user manual explains every setting: [English](docs/manual.md), [Español](docs/manual.es.md), [Français](docs/manual.fr.md), [Deutsch](docs/manual.de.md), [Italiano](docs/manual.it.md), [日本語](docs/manual.ja.md).

No ROM, operating system or disk image is included, and none will be. You need your own `boot.rom` and disks. The core
is tested on one Pocket, so reports are welcome in the issues: say which version, game, disk files and settings.

## What it does

| Feature | Details |
|---|---|
| CPU | 68000 at 10 MHz as the original, or a turbo of about 20 MHz |
| Floppy disks | Two drives, `.xdf`, `.dim`, `.hdm` and `.d88` images. Writes go back to the image on the SD card |
| Game list | One entry per game folder, made by `tools/make_instances.py`. A game of up to seven disks starts with them in place |
| Disk changes | When a game ejects a disk and waits, the core puts in the game's next disk, as you would. Can be turned off |
| Hard disks | SASI `.hdf` and SxSI `.hds` images |
| Saves | The battery-backed SRAM is kept as `sram.sav` and written at Quit; floppy saves go to the disk image |
| Video | The X68000's 15, 24 and 31 kHz screen modes. Modes faster than the Pocket's screen are slowed to about 62 Hz so they show |
| Sound | YM2151 FM and the MSM6258 ADPCM |
| Controls | 2-button, turbo, Mega Drive 3-button, 6-button Magical and Capcom pads, double D-pad and the CyberStick; an on-screen keyboard; the pad as a mouse; keyboard and mouse through the Dock |

## Installing

Download `uniplexed.MillieX68000_<version>.zip` from [Releases](https://github.com/uniplexed/milliex68000/releases) and
unzip it to the root of the SD card, merging folders. Then add your own files to `Assets/x68000/common/`:

- `boot.rom`, the X68000 IPL and character ROM, 1,048,576 bytes: the same file the MiSTer core uses.
- One folder per game with its disk images.

To list your games on the Pocket, run `make_instances.py` (attached to each release, and in `tools/` here) on a
computer with the card in it:

    python make_instances.py <card root>

Then open openFPGA, Computer, X68000 on the Pocket and pick a game. You can also start the core with no game and load
disks from Core Settings. The [manual](docs/manual.md) explains both.

## What has been tested

All on one Pocket, with version 0.5.0 or the test builds before it.

| Game | Result |
|---|---|
| Street Fighter II' Champion Edition | Plays from the list to the fights, with every disk change automatic |
| Akumajou Dracula | Plays from the list, disk 2 read from the second drive. Also as D88 images |
| A-Jax | Reaches the first stage with no menu use |
| Chase H.Q. | Plays (needs the slowed-down fast mode, the default) |
| Heavy Nova | Plays |
| Gradius, Gradius II, Salamander, Nemesis '90 Kai, Detana!! TwinBee | Play |
| Parodius Da! | Plays. It starts with F1, which the Start button sends |
| Konami Music Disk | Plays its FM music |
| SimCity | Plays with the pad as a mouse |
| After Burner | Plays with the pad as a mouse; the game takes no digital joystick |
| Lemmings | Plays |
| Human68k 3.02 on a SASI hard disk | Formatted, files copied and read back after a restart, the SRAM keeping the disk settings |

Writes to XDF and D88 floppy images, the SRAM save and a manual disk change were checked by comparing the files on the
card byte for byte.

## Known issues and limits

- At the Floppy speed setting Real, `.d88` images load at the real drive's pace, clearly slower than at the default.
- With "Native, original Hz" a mode faster than the Pocket's screen shows black. The default slows those modes down.
- TwinBee leaves part of its loading logo at the bottom right of the screen after the switch to its play mode.
- The keyboard through the Dock has not been tried on a Pocket yet.
- Not in this core: the MIDI board, sleep, and save states.

## How it is built

MillieX68000 is a port: most of the machine, from the 68000 to the video and sound chips, is compiled unchanged from the
MiSTer core's RTL, kept as the submodule `upstream/X68000_MiSTer`. Unchanged, that RTL needs 155% of the Pocket's FPGA.
This project replaced the blocks that took the most room with smaller ones the X68000's software cannot tell apart: one
DMA engine shared by four channels, one sector-level floppy controller for every image type, a memory system for the
Pocket's chips, and ten size patches to the sound chip. Each one runs in lockstep with upstream's in a bench. Around the
machine is the project's own layer for the Pocket: disk images through the SD card bridge, the automatic disk change,
the SRAM save, the menu, the pads, mice and keyboards, and the video clock for each X68000 screen mode. The release uses
84% of the FPGA.

[docs/architecture.md](docs/architecture.md) tells how the port got there, which parts are upstream's, which are
patched and which are new.

## Supporting the project

MillieX68000 is free and will stay free. If it is useful to you, a donation helps pay for the test hardware and the time
each release takes.

[![Donate with PayPal](https://www.paypalobjects.com/en_GB/i/btn/btn_donate_LG.gif)](https://www.paypal.com/donate/?hosted_button_id=A72RAVHX98628)

## Building from source

    git clone --recurse-submodules https://github.com/uniplexed/milliex68000

The build needs Quartus Prime Lite 25.1, found through `QUARTUS_ROOTDIR` as its installer sets it, and takes about 20
minutes. It checks the logic and memory budget and the timing, and the second command makes the SD card package:

    python tools/build.py x68000 --release
    PKG_NAME=MillieX68000 python tools/package.py <version>

The benches under `sim/` run with Icarus Verilog, NVC or Verilator found on the PATH (or set `IVERILOG_BIN`, `NVC` or
`OSS_CAD`); each `run.sh` prints PASS or FAIL.

## License

GPL-3.0-or-later (see [`LICENSE`](LICENSE)), except where a file's header says otherwise: `rtl/apf/` and a part of
`rtl/top/core_top.v` are Analogue's core template under Analogue's EULA.

X68000 is a trademark of Sharp. This project is not affiliated with or endorsed by Sharp or Analogue.

## Credits

Puu-san (the FPGA X68000); Sorgelig, Wark, Jamie Blanks and the other contributors of X68000_MiSTer (the MiSTer port);
Jorge Cwik (fx68k); jotego (jt51); David Shadoff (CyberStick); Frazilpop (X68000-Pocket, the automatic disk change and
other Pocket solutions this core follows); defgenx (openfpga-AtariST, the on-screen keyboard); Till Harbaum and Alexey
Melnikov (MiSTer's PS/2 device); Analogue (APF framework, under Analogue's own terms). Details and licences are in
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).

## Use of AI

MillieX68000 was developed with [Claude Code](https://claude.com/claude-code), Anthropic's AI coding assistant. Most of
the new RTL, the tools, the benches and this documentation, translations included, were written with it under the
author's direction. The author chose the design, ran the hardware tests and decided every release. Each change was
checked in simulation benches, and the release builds were tested on a Pocket before publication.
