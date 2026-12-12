# Hardware tests

Every check made on the Pocket, with the build it passed on, and the ones still open. The newest release is near the end.

## Game list from instance JSONs (added 2026-11-23, passed on hardware by F50; again on F65, 2026-12-07)

Changes: `pocket/x68000/data.json` has a first slot "Game" (id 15, parameters 0x113, extension json);
`tools/make_instances.py` writes one instance JSON per game folder of `Assets/x68000/common`
(disk 1 to slot 1 = FDD0, disk 2 to slot 2 = FDD1). Format and parameter bits follow Analogue's APF docs
(data-json, instance-json) and Frazilpop/X68000-Pocket's working release. Checked on the PC only: the package
builds the new `data.json` as valid JSON, and `python tools/make_instances.py --selftest` passes.

- [x] (2026-11-23, 23 instances, Debug core) `python tools/make_instances.py <card> uniplexed.<core name>` on the card; instances land in
      `Assets/x68000/<core folder>/`. (The script defaults to the Debug core's folder.)
- [x] (F38, 2026-11-23) The Pocket lists the games. Picking Akumajou Dracula: black screen. Overlay: the data table
      has ids 0-2 with sizes (T6 = 3F070000, T7 = FDD1's size) but the boot ROM read never finishes (W0 ldr_done = 0,
      T5 = engine in E_WAIT_DONE, retries 0). Not the data path: a boot.rom copied into the game folder changed
      nothing. Cause: a game picked from the list reloads the bitstream (parameters bit 8) and APF never finishes
      the new core's first data slot read; Frazilpop documents the same and fixed it in core_bridge_cmd.v with a
      watchdog that clears and reissues a target command not picked up in 1 s or not finished in 3 s, and clears
      osnotify_inmenu on Reset Enter/Exit. Ported unchanged into rtl/apf/core_bridge_cmd.v for F39. No bench
      covers it yet (the media benches model the bridge, not core_bridge_cmd).
- [x] (F39) The Pocket lists the games under Computer, X68000 (needs a repackaged core: `tools/package.py`).
      If it does not: the instance slot id 15 is the suspect (the docs say the slot must be the first one, and
      do not say what its id must be). Fallback: id 0 for "Game", and move the boot ROM to another id, which
      changes `rtl/pocket/x68_media.sv` (`vd_of`, boot ROM slot) and needs a new bitstream.
- [x] A 2-disk game (Akumajou Dracula) starts from the list with Disk 2 already in FDD1 (it stayed black before).
      F39, 2026-11-23: boots from the list with the bridge watchdog. Played past stage 1 with no disk prompt: Disk 2 read from FDD1.
- [x] (2026-12-01, F47) A game of 3 or more disks (SF2, A-Jax): the first two are mounted and the rest now load automatically (see
      "Automatic disk change" below). The script prints a notice only for a game of more than 7 disks (only the
      first 7 are in the set; the menu loads the rest).
- [x] (2026-12-02, F50; owner's report) The core still starts with no game picked (the Game slot is `required: false`)
      and boot.rom still loads from `Assets/x68000/common`.
- [x] (2026-12-02, F50; owner's report) Reloading the core after choosing a game gives the same result (bit 8 of the
      parameters reloads the core).

## Open: modes faster than the Pocket's screen (F57 stretch, built, not yet on hardware)

Chase H.Q. (62.18 Hz) and Heavy Nova (65.49 Hz) show text and music, then a black screen on F34: the Pocket's
screen takes up to 62 Hz (Analogue FAQ). F57 (2026-12-04, owner's choice: stretch on by default, original always
selectable) adds vertical blank lines to any frame shorter than 1/62 s, so the game runs at most at 62 Hz, as a
taller R04 would; modes at or under 62 Hz are untouched. "Video mode" now has four options: Stretch, Native, and
each with ", original Hz" (no stretch; F60 removed the two "Stretch" framings). The frame buffer is deferred (spec `2026-12-04-fast-mode-stretch-design.md`).

- [x] (2026-12-05, owner's report) Default "Stretch": Chase H.Q. shows and plays with a clean picture, both at 62 Hz
      (F57 Debug) and at 61.46 Hz (F58 test build, release core). Two earlier "still black" reports were the Debug
      core still on F56. Open: the whole leftover text line under the game ("analog joystick driver") shimmers
      every frame (owner, not a slow cursor blink); same at both rates and with F58, so not the stretch. Candidates:
      15 kHz interlace (fields overlaid on the Pocket; authentic), a per-frame write by the game, or the Pocket side.
      Debug overlay check: V0 4th hex digit from the right, low two bits = VMODE (01 = interlace); G4 = R04/R06/R07.
      2026-12-05: gone with "Video mode: Native". Overlay (F58 Debug): G4 = 400103C0 (R04 256, R06 16, R07 240),
      V0 = 203D0210 (VMODE 00, no interlace), 256 x 224 sent. Both framings send the same lines 17-240; "Stretch"
      sends a 224-line window into the scaler's 256-line slot, "Native" 256 lines. Why the Pocket shimmers the
      bottom rows with 224 is unknown (SF2 also sends 224 in "Stretch" with no report): check SF2's bottom rows.
      F59 (2026-12-05, owner's report): the text still shakes in "Stretch"; SF2 does not shake. Closed by F60 (below).
- [x] (2026-12-05, owner's report, F57 Debug) Heavy Nova shows the game with "Stretch" (black with "original Hz").
      Open: a line at the top left flickers. Frazilpop saw the same (`b040bbc`): the display box starting one line
      after VS; their fix sends the nominal 256-line box. 2026-12-05: identical with "Stretch" and "Native".
      F59 (2026-12-05, owner's report): looks right with "Native" (the box is held to 256 lines). "Stretch" still
      sends the short window, so the line is expected there.
- [x] (2026-12-05, F59; owner's report) SF2 looks and runs as on F56 (its mode is under 62 Hz): fine in "Stretch",
      the text does not shake. Final Fight, also in this check, was not tried: the owner does not have it.
- [x] (2026-12-05, owner's report, F57 Debug) "Stretch, original Hz": Chase H.Q. goes black again (the option really
      bypasses the stretch).
- [x] (2026-12-06, F60) Found on F59 (2026-12-05, owner's photo): after switching to "Stretch" with Chase H.Q.
      already running, a static copy of the last lines (about 16: HUD "STAGE" and the car's tail lights twice) shows under the picture.
      Candidate cause, not yet confirmed: "Stretch" sends 224 lines into the 256-line scaler slot and the Pocket
      keeps the other rows from earlier frames.
      2026-12-05 (owner's report): SF2 shows the same strip when changed to "Stretch" in game, so the fault is not
      Chase H.Q.'s. The Pocket does not scale the 224 lines to the slot: "Stretch" draws them at the same size as
      "Native", at the top, over rows it never writes.
      F60 (2026-12-05, owner's choice): the "Stretch" options are removed; "Video mode" is "Native" (default) or
      "Native, original Hz". The owner enlarges the picture with the Pocket's integer scaling in Display Modes.
      Passed on hardware (2026-12-06, owner's report): no strip, no shaking text. Not covered: the 24 kHz "Native"
      box is 424 lines in a 512-line slot (not seen on hardware).
- [x] Dropped (2026-12-06, owner's decision; seen once, not reproduced): while driving in Chase H.Q., pressing A+B went back to the text prompt.
      The core maps A and B only to joystick buttons 1 and 2 (`x68_input.sv`, no reset or exit combination).
      What is left: the Human68k text of the start, no music, typing does nothing. Cause unknown; repeatability to be
      tested (also: A or B alone, "Native", a photo of the Debug overlay in the stuck state).
      2026-12-06 (owner's report): it has not happened again. Kept open: seen once, never explained.
- [x] Raster effects in Chase H.Q. and Heavy Nova (road, split screens) are in place: a raster interrupt line (R09)
      past the original R04 gets no line event in the added lines (F58), as on the real machine.
      Both fine (2026-12-06, F60, owner's report).
- [x] (2026-12-05) 62 Hz stays the default: 61.46 Hz (`FALLBACK=1`) showed the same picture and the same text
      flicker, so it buys nothing and slows the game more.

## SRAM as an APF nonvolatile slot (F63, added 2026-12-06)

- [x] (2026-12-06, F64 on hardware; owner's report) No "Load SRAM"/"Save SRAM" in the menu; a game run and Quit
      leaves `Saves/x68000/common/sram.sav`. "TEST SASI": `SWITCH` HD_MAX = 1, Quit, reopen with no menu action:
      `DIR C:` shows the hard disk (the SRAM came back on its own).
- [x] (2026-12-06, F64; owner's report) Regression: SF2 reaches the first fight with every disk change automatic.

## Start also sends F1, player 2 F2 (F48, added 2026-12-01)

While the on-screen keyboard is hidden and the pad mouse is off, Start sends RUN and F1 (pad 2: F2). Checked on the
PC: `sim/pocket/tb_input.sv` (make and break codes, no stuck key when the keyboard opens with Start held, nothing
with the keyboard shown or the pad mouse on).

- [x] (2026-12-01, F48; owner's report) Parodius Da! starts with the pad's Start button.
- [x] (2026-12-01, F48; owner's report) A game already played with Start as RUN (SF2) behaves as before.
- [x] (2026-12-01, F48; owner's report) With the pad mouse on, Start does nothing in the game (it still toggles the mouse with the keyboard shown).

## D88 and hard disk on hardware (added 2026-12-01)

- [x] (2026-12-01, F48; owner's report, twice) "TEST Dracula D88" from the list (both disks converted from the DIM originals to D88) boots and reads disk 2
      from drive 1, as the DIM original does. `build/make_d88_media.py` writes it to the card.
      Result: disk 1 boots, music plays on a black screen for 2 to 3 minutes, then the game starts. It works but loads
      far slower than DIM/XDF: fdu reads a D88 at the real drive's rotation speed (`timed`, as upstream's D88 path),
      and the "FDD wait (XDF/DIM)" setting does not apply to it. Whether 2-3 minutes is the real drive's pace is open.
      F49 fixes the lost turn per sector (see fit-log F49):
- [x] (2026-12-02, F49; owner's report) "TEST Dracula D88" loads in about 30-40 s, not 2-3 minutes.
- [x] (2026-12-02, F50; owner's report) Menu "FDD wait / D88": at "Disable" (default) the D88 loads as on F49; at "D88 real" it still boots and
      plays, more slowly.
- [x] (2026-12-02, F51 release; owner's report: Disable is slower, times not recorded) F51, D88 real speed by default: on the release core (no saved settings) "TEST Dracula D88" loads clearly slower
      than 30-40 s with "FDD wait / D88" untouched ("Disable"), and in about 30-40 s with "D88 turbo".
- [x] (2026-12-02, F52; owner's report) "Floppy speed" at "Real" (default): an XDF/DIM game (SF2 from the list, with its automatic disk changes)
      boots and plays, more slowly than on F50; "Turbo drives" loads as fast as before.
- [x] (2026-12-06, F60; owner's report, after "Reset all to default") F52 default: on a core with no saved settings
      "Floppy speed" shows "Turbo drives".
- [x] (2026-12-03, F54 on hardware; card compared byte for byte) F54 sector writes: boot "TEST Write XDF" and
      "TEST Write D88", wait 10 s, quit. Pass: on the card both images hold TEST.TXT with "WRITETEST", and no D88
      sector header changed.
- [x] (2026-12-03, F54; owner's ruling: the F54 sector-write check covers it) A D88 write: needs a program that saves
      to a floppy. Pass: the save is there after reloading the core.
- [x] (2026-12-04, F56) SRAM save and load: boot "TEST SRAM" (slot 5 = a 16 KB `test.ram` filled with 0xFF), choose
      "Save SRAM", wait 10 s, quit. Pass: `test.ram` on the card starts with 82 77 36 38 30 30 30 57. Then "Load SRAM"
      on a later boot restores it.
      (2026-12-03: save passed in the "TEST SASI" session, `sasi.ram` has the signature and HD_MAX = 1 at 0x5A.
      2026-12-04: load passed: after quitting the core, "Load SRAM" (pick `sasi.ram` in the file browser) and Reset
      gave Human68k its hard disk back. The SRAM is not loaded on its own when a game starts: "Load SRAM" is needed.)
- [x] (2026-12-04, F56) Hard disk write and read: boot "TEST SASI" (Human68k 3.02 system disk freely released by Sharp, kept on the card
      only; `blank-10mb.hdf` as SASI HD; `sasi.ram` in the SRAM slot), set HD_MAX with SWITCH, "Save SRAM", initialise
      and partition the disk with FORMAT, copy a file, quit, and read it back ("Load SRAM" and reset first).
      (2026-12-03, F54: FAILED at initialisation, byte 0 of the partition table lost; see `fit-log.md`.)
      (2026-12-03, F55: initialisation, partition format and system transfer written correctly, "X68K" header
      intact, but the partition entry at 0x410 is zero, so Human68k gives the disk no drive letter. Cause: the SASI
      buffer's write hit on a block loaded by a read does not mark it dirty, so the write is never flushed. Upstream
      SASI has the same line; its SxSI paths set the flag. Evidence in main checkout `build/hdd-f55-evidence`.)
      (2026-12-04, F56: PASSED. FORMAT initialised and partitioned the disk with the system transferred; after a reset
      `C:` exists (volume "test", COMMAND.X 28,382 bytes, about 10 MB free); `COPY CONFIG.SYS C:` worked, and after
      quitting the core, reopening, "Load SRAM" and Reset, `DIR C:` still lists it.)
- [ ] Dock keyboard and mouse: pending (the owner has a Dock). Pass: keys typed on a USB keyboard reach Human68k's
      prompt, and a USB mouse moves the pointer in SimCity.

## Audio resampler (F65, added 2026-12-07; first listen on the Pocket: sounds good, checks below still open)

- [ ] Listen to Gradius II, R-Type and Cotton (among the worst measured) on F65 and on F64, same scene, headphones.
      Pass: F65 has less harshness in high notes and percussion; no clicks, dropouts or change of volume, and left and
      right stay where they were.
- [ ] A game that plays ADPCM voices (Akumajou Dracula, Final Fight): voices sound as before or cleaner.

## 0.5.1 on the Pocket (F67, 2026-12-09)

- [x] Street Fighter II' with Video mode on Arcade fill: the picture fills the screen. Switching between Native and
      Arcade fill during play leaves no stale rows. (Owner's report.)
- [x] Street Fighter II' on 2 Button, and on Capcom 6 with JOY1 MODE on CPSF: the D-pad moves without attacking, and
      Capcom 6 gives the six attacks. (Owner's report.)
- [x] Phalanx, Chase H.Q. and the sound: as on 0.5.0. (Owner's report.)
- [ ] Turbo Off: L and R do nothing in 2 Button; a held A is a held button.
- [x] Turbo in 2 Button, R at 15 per second, in Street Fighter II': holding A gives one attack, holding R and A repeats
      it. (2026-12-12, owner's report. Phalanx and R-Type fire on their own while the button is held, so they do not
      show the turbo.)
- [ ] Turbo in 2 Button: the 10 and 30 options, one L option, and B.
- [ ] Turbo with MegaDrive 3: A, B and Y repeat. With Capcom 6 in Street Fighter II' and a turbo option chosen: L and R
      are attacks and nothing repeats. Double-DPad: Start repeats, Select opens the keyboard once, as before.
- [ ] With the on-screen keyboard or the pad mouse on, R is the mouse's right button, no turbo.
- [ ] Release package: the 11 items in the order of the manual's picture; "Swap, MiSTer" moves the pad to port 2 with
      its turbo; Eject, NMI, Power and Inject SxSI driver still act from the shorter Disk / buttons list.
- [ ] Debug package: Debug info second, Keyboard / pad swap not shown.
- [x] Saved settings, updating from an earlier 0.5.1: the debug core kept CPU speed Turbo and Visible memory 4MB, and
      Joy1 type went from Capcom 6 to its default, 2 Button. The release core kept its settings from one F68 package to
      the next. (2026-12-12, owner's report.)
- [x] Floppy speed: the core starts at Turbo drives and Street Fighter II' loads fast without touching the menu
      (2026-12-12, owner's report). The first F68 package failed this the same day: the list's default was wrong, see
      fit-log F68.

## Game results on F34 (2026-11-23)

- SimCity: works (mouse; Frazilpop's core has none).
- Chase H.Q., Heavy Nova: black screen, see above.
- Not yet tried: Cotton (Frazilpop issue #2), Lemmings, Populous, After Burner with the mouse click, Parodius Da!
  with F1. All are on the card in `Assets/x68000/common`.

- Open (2026-12-06, F60 Debug; owner's report and two photos): Lemmings is playable; moving horizontal streaks on
  the right part of some lines. Overlay: G3 891C7C60, G4 8DC288A0 (768 x 512, 31 kHz), scan clock F0CB (75.25 MHz:
  a "60 fps 31k" setting, pixel rate about 37.6 MHz on the 40 MHz video bus), {width, height} 768 x 512.
  The streaks reach into the debug overlay's right padding (image pixels shifted left inside the box), and the
  overlay is drawn after the core's video, so the pixels are lost after it (inference from the photo; the video
  output stage or the Pocket's side).
  2026-12-06 (owner's report): no streaks with "Normal, original", the menu's default. So the fault comes with the
  "60 fps 31k" setting at 768 wide; whether narrower modes with that setting show it was not tried.

  F61 (2026-12-06, owner's choice): both "60 fps 31k" options are removed from the menu. To check on hardware.

## Open: raster copy stopped mid-block (Frazilpop `ae774da`, reviewed 2026-12-06)

- Verdict by reading, no bench yet: the fault applies here. `rastercopy.vhd` is compiled from upstream unchanged:
  a stop (a program's write to the raster copy port with bit 3 clear) goes idle while the memory side is still on a
  block. A start made then pulses `cpy` while `tv_burst` still has `k_go` set, so that request is dropped, and the
  old block's acknowledge is taken for the new copy's first block: that block of the destination is silently not
  copied. Frazilpop's memory side differs and hung the CPU instead (Strider).
- Fix to port: their `st_DRAIN` state (busy stays until the block in hand is acknowledged; no start while stop is
  active), as a patched copy of `rastercopy.vhd`, with a start/stop random-timing bench against `tv_burst`.
- [x] (2026-12-06, F64 on hardware; owner's report) Ported as `rtl/video/rastercopy.vhd` (F64, bench `sim/rcpy`).
      Chase H.Q. and Heavy Nova played for some minutes: no missing line blocks, no garbage.

## Automatic disk change (F42, added 2026-11-24, not yet tried on hardware)

The core swaps the next disk of the game's list into a drive when the program ejects it (Frazilpop's rule, one 10 ms
tick; `rtl/pocket/x68_disk_swap.sv`). Replaces the old "Not started: automatic disk change on eject" section.
Checked on the PC only: `tb_disk_swap` and the media benches, plus the F42 fit (see `docs/fit-log.md`).

Run the checks that read W3 on the Debug core (F47 or later: F44-F46 read the set mask as `7F` for every game, see
`docs/fit-log.md` F47). The release core (`uniplexed.MillieX68000`) is the same
RTL with the Debug info setting tied off, so it has no overlay; its instance files need
`python tools/make_instances.py <card> uniplexed.MillieX68000`.

Each check below gives its pass condition and, with Debug info on, the overlay's W3 (x68_disk_swap's `dbg`). Read
W3 = `ABCDEFGH` (hex) as:

- `ABCD`: the drives' files and the set. `ABCD` = drive 0 file x 0x2000 + drive 1 file x 0x400 + next pointer x
  0x80 + set mask (bit i = file i present). Files and pointer count from 0 (file 0 = slot 1, file 1 = slot 2, 2-6
  = slots 9-13). After the core load: drive 0 on 0, drive 1 on 1, pointer 2, so `ABCD` = 0500 + mask.
- `E`: swaps made (mod 16).
- `F`: 8 = drive 1 is a candidate (the program ejected it and it is still empty), 4 = drive 0 is, 2 = a Reset
  restore is pending, 1 = the set has a next file to give.
- `GH`: 80 and up = waiting (a candidate and nothing holding the swap); the low 7 bits are the 5 s wait in 40 ms
  units (it counts while waiting, whatever the motor; 7D = 5 s).

Failure signatures, in general: the game asks for a disk and `F` has no 8 or 4: the program's eject was not seen
or the drive's ejected latch is low (a disk is in). `F` has the candidate but `GH` stays under 80: something holds
the swap (the Pocket menu open, a sector in flight or a write not yet back in the image, the machine in reset,
setting Manual) or `F` lacks the 1 (no next file). `E` goes up while the drive holds a disk: a stale candidate (the
bug this check guards).

- [x] (2026-11-30, instances written to the card for both cores, SF2 in slots 1, 2, 9, 10) Instances on the SD: `python tools/make_instances.py F:/` (not run by the build agent: the card was not
      attached; owner to run it). Pass: each game folder has its instance JSON, sets of more than 2 disks list
      them in slots 1, 2, 9-13.
- [x] (2026-12-01, F47) SF2 from the list reaches the first fight with no menu: every disk change is automatic. Pass: at each
      disk prompt the next disk loads within about 3 s (1 s after the drive's motor stops). W3 after the load
      `050F0100`; while drive 1 waits `050F09xx` with `xx` 80 and up; after the first change `098F1100`, after
      the second `6A0F2100` (seen on hardware: the second change goes into drive 0; SF2 asks for each disk once).
- [x] (2026-12-01, F47; owner's report, W3 not recorded) A-Jax from the list reaches the first stage with no menu. Pass: as SF2. W3 after the load `05070100`, after
      the change `09871100`.
- [x] (2026-12-01, F47; owner's report, W3 not recorded) Akumajou Dracula (2 disks) plays as on F39: Disk 2 from FDD1, no prompt. Pass: no change ever happens. W3
      `05030000` throughout (`F` = 0: a set of two has no next file; `E` stays 0).
- [x] (2026-12-01, F47) Gradius plays as on F39. Pass: as on F39. W3 `05010000` (a set of one) and `E` stays 0.
- [x] (2026-12-02, F50 Debug; owner's report) FDD1 loaded by hand from the menu during a game still works. Pass:
      drive 1 reads the menu's file and the automatic change does not override it. W3: `ABCD` shows drive 1 on file 1
      (the menu's slot 2); `E` does not count the menu's change. Seen on SF2: `050F0100` at load, `098F1100` after the
      first change, `058F1100` after loading disk 3 by hand into FDD1, `660F2100` after the next automatic change
      (disk 4 into drive 0). A disk loaded by hand into FDD0 without picking the game from the list leaves the set
      empty (`05000800`, the game waits for disk 2), as expected.
- [x] (2026-12-01, owner) The menu shows "Disk change / SxSI boot" (2026-12-01: the separate "Disk change" and "SxSI driver on boot"
      entries were past the 11 Core Settings entries the Pocket shows with 5 reloadable data slots, and never
      appeared; merged into one list). Pass: the release shows all 11 entries, the last "Visible memory"; the
      Debug core shows up to "Video mode". Its four values set the drive change and the SxSI boot driver as before.
- [x] (2026-12-01, owner's report on A-Jax, disks loaded by hand, W3 05000000) Setting Manual ("Disk change / SxSI boot": Manual) behaves as on F39: no automatic swap. Pass: the game stays at its "insert disk" prompt until
      a disk is loaded from the menu. W3: `E` stays 0, `F` shows the candidate (9 for drive 1), `GH` under 80.
- [x] (2026-12-01, F47; owner's report on A-Jax after its change, W3 not recorded) Reset after several swaps boots the System disk again. Pass: the game boots from disk 1 as at power-up and
      drive 1 holds disk 2 again. W3 `ABCD` back to the load value (`050F` for SF2), `E` kept; `F` shows 2 (restore
      pending) for about 0.5 s while the two drives are put back.
- [x] (2026-12-01, F47; owner's report, W3 not recorded) A 2-disk game (Akumajou Dracula) Reset under Auto. Pass: the game boots again and reads Disk 2 normally.
      Expected: drive 1 is empty for about 1.3 s after the Reset (its restore mount comes 0.5 s after drive 0's
      and takes the long pulse, 0.82 s), then returns; a game that reads drive 1 at once may show "not ready"
      once and retry. W3 `05030000` after, `F` = 2 during the restore.
Test media (written to the card 2026-12-01 from copies of the Akumajou Dracula disks): the list entries
"TEST Dracula DIM+XDF" and "TEST Dracula XDF+DIM" for the two checks around this note (pass: the game boots and
reads disk 2 from drive 1, as the all-DIM original does), and `common/TEST SASI/blank-10mb.hdf` for the SASI
check. Delete the TEST folders and their JSONs after testing.

- [x] (2026-12-01, F47; owner's report, both TEST Dracula sets) A game with a DIM and an XDF file in the same set: after a Reset under Auto each drive reads its own image
      (drive 0 still boots, and the DIM disk's directory lists correctly in drive 1).
- [x] (2026-12-01, F47; owner's report, both TEST Dracula sets) First boot of a set mixing DIM and XDF (core loaded from the list, no Reset). Pass: drive 0 boots and the
      other format's disk lists correctly in drive 1 (try both orders: DIM first, XDF first). Failure signature:
      the boot fails or drive 0/1 shows garbage or "read error": the core load's mounts took one size for both
      drives (the data table scan's short pulse is the fix; `sim/fdd/run_ipl_insert.sh` FIRSTBOOT=1 pins it).
- [x] (2026-12-01, F47; owner's report with a blank 10 MB image) Mounting a SASI image (SASI HD, slot 3) from the menu mid-game, floppies still readable. Pass: the machine
      resets (a SASI mount resets it) and boots again, the floppies remounted on their current files and both
      read correctly, and no disk change fires on its own after the reset. W3: `E` unchanged by the reset, `F` without 8 or 4 once the disks are back
      in. Do not mount it within 0.5 s of a floppy change (the shared image size, a known ceiling).
- [x] (2026-12-01, F47; owner's report, W3 not recorded) Boot with the Turbo CPU setting ("CPU / video frequency": Turbo, original). Pass: SF2 reaches the first
      fight with every change automatic, as at Normal (the engine's waits count clk_sys, not the CPU clock). W3 as
      in the SF2 check.
- [x] (2026-12-06, F64 on hardware; owner's report, card compared byte for byte) A manual menu change no longer writes the old
      disk's sector into the newly loaded file: x68_media drops a drive's sector writes from the 008A until the
      mount pulse has come and gone (the old disk's sector is lost: its file is gone from the slot). Try: save in a
      game, then load another file into the same drive from the menu; the new file must be unchanged.
      Result: "TEST Write XDF" booted, an SF2 disk loaded into FDD0 from the menu within 2-3 s, 10 s, Quit: all four
      SF2 images on the card are identical to the originals.

## Superseded: automatic disk change on eject (built, see "Automatic disk change" above)

Superseded: built as the "Automatic disk change" section above (Frazilpop `180306a` rule, x68_disk_swap).
