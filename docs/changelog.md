# Changelog

The 0.5.1 changes are in the [README](../README.md#what-is-new-in-051).

## What is new in 0.5.0

The first public release, on 2026-12-06.

| Part | What it does |
|---|---|
| CPU | The 68000 at 10 MHz, or a turbo of about 20 MHz |
| Floppy disks | Two drives with `.xdf`, `.dim`, `.hdm` and `.d88` images, written back to the card. Floppy speed picks the real drive's pace or no waits |
| Disk changes | Automatic for games of up to seven disks: when a game ejects a disk and waits, the core puts in the next one |
| Game list | One entry per game folder, written by `make_instances.py` |
| Hard disks | SASI `.hdf` and SxSI `.hds` images |
| Saves | The battery SRAM kept as `sram.sav`, written at Quit |
| Video | The 15, 24 and 31 kHz screen modes; modes faster than the Pocket's screen are slowed to about 62 Hz |
| Sound | YM2151 FM and MSM6258 ADPCM |
| Controls | 2-button, turbo, Mega Drive 3-button, 6-button and CyberStick pads, an on-screen keyboard, the pad as a mouse, and keyboard and mouse through the Dock |
