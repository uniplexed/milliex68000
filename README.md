<p align="center"><img src="docs/logo/milliex68000.svg" alt="Millie, the MillieX68000 logo, holding a small twin-tower X68000" width="160"></p>

# MillieX68000

<p align="center"><a href="https://www.paypal.com/donate/?hosted_button_id=A72RAVHX98628"><img src="https://img.shields.io/badge/Donate-PayPal-00457C?style=for-the-badge&logo=paypal&logoColor=white" alt="Donate with PayPal"></a></p>

<p align="center">MillieX68000 is free. If it is useful to you, <a href="https://www.paypal.com/donate/?hosted_button_id=A72RAVHX98628">a donation</a> helps keep it going.</p>

MillieX68000 runs the Sharp X68000 home computer on the Analogue Pocket, as an openFPGA core. The machine's chips are
MiSTer's X68000 RTL, ported with a new hardware layer for the Pocket: disk images through the SD card, the memory chips,
video, sound, the pads and the menu.

| Part | Details |
|---|---|
| CPU | 68000 at 10 MHz as the original, or a turbo of about 20 MHz |
| Floppy disks | Two drives, `.xdf`, `.dim`, `.hdm` and `.d88` images. Writes go back to the image on the SD card |
| Disk changes | When a game ejects a disk and waits, the core puts in the game's next disk, as you would. Can be turned off |
| Hard disks | SASI `.hdf` and SxSI `.hds` images |
| Saves | The battery-backed SRAM is kept as `sram.sav` and written at Quit; floppy saves go to the disk image |
| Video | The X68000's 15, 24 and 31 kHz screen modes. Modes faster than the Pocket's screen are slowed to about 62 Hz so they show; arcade conversions in 384 x 224 fill the screen |
| Sound | YM2151 FM and the MSM6258 ADPCM |
| Controls | 2-button, Mega Drive 3-button, 6-button Magical and Capcom pads, double D-pad and the CyberStick; turbo on L or R; an on-screen keyboard; the pad as a mouse; keyboard and mouse through the Dock (not tried on a Pocket yet) |

The user manual explains every setting: [English](docs/manual.md), [Español](docs/manual.es.md), [Français](docs/manual.fr.md), [Deutsch](docs/manual.de.md), [Italiano](docs/manual.it.md), [日本語](docs/manual.ja.md).

No ROM, operating system or disk image is included, and none will be: you need your own `boot.rom` and disks. The core
is tested on one Pocket, so reports in the issues help. Say which version, game, disk files and settings.

## What is new in 0.5.1

| New | What it does |
|---|---|
| Arcade fill | The new default Video mode. Arcade conversions in the X68000's 384 x 224 mode, such as Street Fighter II', fill the screen. Native keeps the whole screen area with its border |
| Sound | The 62.5 kHz mix is resampled to the Pocket's 48 kHz with a 96-phase filter, which cuts the aliasing measured in high notes |
| Floppy speed | Starts at Turbo drives every time. 0.5.0 started at Real, the slow setting, although its manual said Turbo drives |
| Turbo | A new menu item: hold L or R and the fire buttons repeat at 10, 15 or 30 presses a second. It works with every pad type that does not use L and R, and takes the place of the 2 Turbo type |
| Menu | Grouped as System, Disks, Video and Controls. CPU speed is the new name of CPU / video frequency, and Keyboard / pad swap joins the keyboard layout and the player swap. The pad types, the keyboard layout and the swap go back to their defaults once after updating from 0.5.0 |
| Icon | The core has its icon in the Pocket's menu |
| Plugin | The [MillieX68000 Games plugin](https://github.com/uniplexed/milliex68000-games-plugin) writes the game list from pupdate or Pocket Sync, and hides the entry of a game whose disks are gone |
| Game list | A disk counts as a boot disk only with a boot sector as well as `HUMAN.SYS`, and a boot disk goes first when the first disk by name does not boot (Phalanx) |
| Controllers | The manual lists the pad type for each game that reads the joystick port in another way, such as Capcom 6 for the six attacks of Street Fighter II' |

Older versions: the [changelog](docs/changelog.md) has 0.5.0.

## Installing

Download `uniplexed.MillieX68000_<version>.zip` from [Releases](https://github.com/uniplexed/milliex68000/releases) and
unzip it to the root of the SD card, merging folders. Then add your own files to `Assets/x68000/common/`. New to this?
[Getting started](docs/getting-started.md) goes from an empty card to a game.

- `boot.rom`, the X68000's IPL and character ROM in one file of 1,048,576 bytes, goes directly in that folder. It is the
  same file the MiSTer core uses.
- The games go in the same folder, one subfolder per game with its disk images.

The Pocket lists a game only when it has an entry for it. To write the entries, run the
[MillieX68000 Games plugin](https://github.com/uniplexed/milliex68000-games-plugin) in pupdate or Pocket Sync, or
`make_instances.py` (attached to each release) on a computer with the card in it (see the
[manual](docs/manual.md#from-the-game-list)):

    python make_instances.py <card root>

On the Pocket open openFPGA, then Computer, then X68000, and pick a game from the list. The core loads `boot.rom` and the
game's disks, and the X68000 boots from the first drive. When the game asks for another disk, the core puts it in by
itself.

To start without a game, pick the core's own entry in the same list, then load a disk into FDD0 from Core Settings.

To leave, use Quit in the Pocket's menu. The Pocket writes the X68000's battery SRAM to the SD card then.

The [manual](docs/manual.md#what-you-need) lists each file.

## More

<details>
<summary><b>What has been tested</b></summary>

Everything was tested on one Pocket. [docs/compatibility.md](docs/compatibility.md) lists each game tried, with the
version it ran on, and [docs/hw-tests.md](docs/hw-tests.md) logs every hardware check.

Writes to XDF and D88 floppy images, the SRAM save and a manual disk change were checked by comparing the files on the
card byte for byte.

</details>

<a id="known-issues-and-limits"></a>
<details>
<summary><b>Known issues and limits</b></summary>

- In 0.5.0 the floppies start at Real, the slow setting. Update to 0.5.1, or choose Turbo drives in the menu.
- With either of the "original Hz" video modes, games whose screen mode is faster than the Pocket's screen show black.
  Chase H.Q. and Heavy Nova do. The other two video modes slow them down so they show.
- A game with more than seven disks needs the rest loaded from the menu.
- Some games read the joystick port as a pad other than the standard joystick. They start with the default 2 Button;
  the [manual](docs/manual.md#pad-types) says which type gives them every button.
- A keyboard and a mouse through the Dock have not been tried on a Pocket yet.
- Turbo was tried on a Pocket at 15 presses a second with the 2 Button pad. The other rates and pad types passed in
  simulation only.
- Not in this core: the MIDI board, sleep, and save states.

</details>

<details>
<summary><b>How it is built</b></summary>

![Which chip of the Pocket holds each of the X68000's memories](docs/memory-layout.svg)

[docs/memory.md](docs/memory.md) has the addresses, how each chip is shared, the timing budgets and the saves.
[docs/architecture.md](docs/architecture.md) shows the parts of the core and how they work together, and how the port got
from 155% of the Pocket's FPGA to 85%. [docs/upstream.md](docs/upstream.md) says which parts are upstream's, patched or new.

![The X68000's parts and the Pocket memories they use](docs/memory-components.svg)

</details>

<details>
<summary><b>Artwork</b></summary>

The logo is Millie with a small X68000, and the core's icon in the Pocket's menu comes from it. MillieX68000 ships no
banner, because every X68000 core shares the `x68000` platform and its image comes from the openFPGA library.

</details>

<a id="supporting-the-project"></a>
<details>
<summary><b>Supporting the project</b></summary>

MillieX68000 is free and will stay free. If it is useful to you, a donation helps pay for the test hardware and the time
each release takes.

[![Donate with PayPal](https://www.paypalobjects.com/en_GB/i/btn/btn_donate_LG.gif)](https://www.paypal.com/donate/?hosted_button_id=A72RAVHX98628)

</details>

<details>
<summary><b>Building from source</b></summary>

    git clone --recurse-submodules https://github.com/uniplexed/milliex68000

The benches under `sim/` run with Icarus Verilog, NVC or Verilator found on the PATH (or set `IVERILOG_BIN`, `NVC` or
`OSS_CAD`); each `run.sh` prints PASS or FAIL.

Building needs Quartus Prime Lite 25.1, found through `QUARTUS_ROOTDIR` as its installer sets it, and takes about 20
minutes. `build.py` also checks the logic and memory budget and the timing, and `package.py` makes the SD card package:

    python tools/build.py x68000 --release
    PKG_NAME=MillieX68000 python tools/package.py <version>

`python tools/make_diagrams.py` redraws the diagrams in `docs`.

</details>

<details>
<summary><b>License and credits</b></summary>

GPL-3.0-or-later (see [`LICENSE`](LICENSE)), except where a file's header says otherwise: `rtl/apf/` and a part of
`rtl/top/core_top.v` are Analogue's core template under Analogue's EULA.

X68000 is a trademark of Sharp. This project is not affiliated with or endorsed by Sharp or Analogue.

**Credits**

Puu-san (the FPGA X68000); Sorgelig, Wark, Jamie Blanks and the other contributors of X68000_MiSTer (the MiSTer port);
Jorge Cwik (fx68k); jotego (jt51); David Shadoff (CyberStick); Frazilpop (X68000-Pocket, the automatic disk change and
other Pocket solutions this core follows); defgenx (openfpga-AtariST, the on-screen keyboard); Till Harbaum and Alexey
Melnikov (MiSTer's PS/2 device); Analogue (APF framework, under Analogue's own terms). Details and licences are in
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).

<a id="use-of-ai"></a>

MillieX68000 was developed with [Claude Code](https://claude.com/claude-code), Anthropic's AI coding assistant. Most of
the new RTL, the tools, the benches and this documentation, translations included, were written with it under the
author's direction. The author chose the design, ran the hardware tests and decided every release. Each change was
checked in simulation benches, and the release builds were tested on a Pocket before publication.

</details>
