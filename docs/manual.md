# MillieX68000 user manual

[English](manual.md) | [Español](manual.es.md) | [Français](manual.fr.md) | [Deutsch](manual.de.md) | [Italiano](manual.it.md) | [日本語](manual.ja.md)

For MillieX68000 0.5.1 on the Analogue Pocket.

MillieX68000 is an FPGA core for the Analogue Pocket that runs the Sharp X68000 home computer. It is ported from the
X68000 RTL of the MiSTer project, Puu-san's FPGA X68000, which recreates the computer's chips in the FPGA. It reads
floppy disk images and SASI and SxSI hard disk images, and keeps the computer's battery-backed SRAM on the SD card. It
is an openFPGA core. It comes with no ROM, no operating system and no disk image: you supply your own.

## Contents

1. [What you need](#what-you-need)
2. [Starting a game](#starting-a-game)
3. [Controls](#controls)
4. [The menu](#the-menu)
5. [Floppy disks](#floppy-disks)
6. [Hard disks](#hard-disks)
7. [Saves](#saves)
8. [Speed](#speed)
9. [Things a game does that look like faults](#things-a-game-does-that-look-like-faults)
10. [When something goes wrong](#when-something-goes-wrong)

## What you need

Download `uniplexed.MillieX68000_0.5.1.zip` from [Releases](https://github.com/uniplexed/milliex68000/releases) and
unzip it to the root of the SD card, merging folders. The core goes to `Cores/uniplexed.MillieX68000/`. Then add your
own files to `Assets/x68000/common/`:

| File | What it is |
|---|---|
| `boot.rom` | The X68000's IPL and character ROM in one file of 1,048,576 bytes. It is the same `boot.rom` the MiSTer X68000 core uses. The core loads it by name |
| One folder per game | The game's floppy images: `.xdf`, `.dim`, `.hdm` or `.d88` |

The card then looks like this:

    Assets/x68000/common/
        boot.rom
        Akumajou Dracula/
            Disk 1.xdf
            Disk 2.xdf
        Gradius/
            Gradius.dim

Hard disk images can go in the same place. See [Hard disks](#hard-disks).

## Starting a game

### From the game list

The Pocket lists a game only when it has an instance file for it: a small JSON file that names the game's folder and its
disks. Two tools write one for each game folder, by the same rules.

With pupdate or Pocket Sync, add the MillieX68000 Games plugin,
`https://github.com/uniplexed/milliex68000-games-plugin`, and run it with the card selected. It asks nothing, so
pupdate's "Update All" runs it too. An entry whose disks are gone moves to `uniplexed-MillieX68000-hidden/` at the
card's root, and comes back when they return.

Without those apps, run `make_instances.py`. It comes as a separate file with each
[release](https://github.com/uniplexed/milliex68000/releases), not inside the core's zip, and it needs Python 3 (on
Windows the command may be `py`). With the card in a computer:

    python make_instances.py <card root>

The script never deletes an entry, so remove the JSON of a game you take off the card by hand.

The files go to `Assets/x68000/uniplexed.MillieX68000/`, one per game folder. For each game:

- the disks are taken in name order, so name them so that disk 1 sorts first;
- when the first disk by name is not a boot disk, one that is moves to the front. A boot disk has a boot sector and
  `HUMAN.SYS` on it. Among several, the one with "system" in its name is taken, or else the first by name. This check
  does not look inside `.d88` images, which keep name order;
- up to seven disks go into the set. The first goes into drive 0 (FDD0), the second into drive 1 (FDD1), and the rest
  wait for the [automatic disk change](#the-automatic-disk-change). For a game with more than seven disks the plugin
  and the script print a notice: load the extra disks from the menu.

Run the plugin or the script again after adding games.

On the Pocket open openFPGA, then Computer, then X68000, and pick a game. The core loads `boot.rom` and the game's
disks, and the X68000 boots from drive 0.

### With no game

You can also start the core without picking a game: in openFPGA, Computer, X68000, the list has an entry for the
core itself next to the games. The X68000 starts and its IPL asks for a disk. Open the
Pocket's menu, go to Core Settings and load a disk image into FDD0, and the second disk into FDD1 if the game has
one. If the X68000 does not boot from the disk by itself, choose Reset.

A game started this way has no disk set, so there is no automatic disk change: you change disks by hand from the menu
when the game asks.

### Leaving

Open the Pocket's menu and choose Quit. That is when the Pocket writes the SRAM to the SD card, so leave with Quit
instead of switching the Pocket off mid-game. See [Saves](#saves).

## Controls

| Pocket | X68000 |
|---|---|
| D-pad | Joystick |
| A, B | Buttons 1 and 2 |
| X, Y, L, R | Buttons 3 to 6, for the pad types that have them. With [Turbo](#turbo) on, L or R is the turbo key |
| Start | RUN. Also the F1 key (F2 for player 2) |
| Select | Shows or hides the on-screen keyboard |

Some games, Parodius Da! among them, start with F1 instead of a joystick button, so Start sends it as well. Start sends
F1 only while the on-screen keyboard is hidden and the pad mouse is off.

The Pocket's Controls menu changes which of its buttons is which.

A second controller, through the Dock, is player 2. [Keyboard / pad swap](#keyboard-pad-swap) can exchange the two players.

### The on-screen keyboard

Select shows the X68000's keyboard over the picture. While it is shown, the pad does not reach the game as a joystick.

- The D-pad moves between keys.
- A presses the key under the cursor, and holds it while you hold A. SHIFT, CTRL and the other modifier keys stay down
  until the next key is released, so press the modifier first and then the key.
- B or Select hides the keyboard.
- Start turns the pad mouse on or off.

The keyboard has the X68000's OPT.1 and OPT.2 keys, which some games use.

### The pad as a mouse

Some games need a mouse: SimCity, and After Burner, which takes no digital joystick. To use the pad as one:

1. Press Select to show the keyboard.
2. Press Start. The word MOUSE shows at the top left for about two seconds.
3. Press Select to hide the keyboard.

Now the D-pad moves the mouse, A or L is the left button and B or R is the right button. The pad is not a joystick
while the pad mouse is on. Do the same three steps again to go back: the word JOYSTICK shows.

### Keyboard and mouse through the Dock

With the Pocket in the Dock, a USB keyboard and a USB mouse work as the X68000's own. [Keyboard / pad
swap](#keyboard-pad-swap) sets how the keys map. The keyboard, the mouse and a second pad through the Dock have not been tried on a Pocket yet.

## The menu

With a game running, open the Pocket's menu and go to Core Settings. Core Settings has entries to load a file into
FDD0, FDD1, SASI HD and SxSI HD, and the core's items, in four groups, numbered as in the picture. On the Pocket they
form one plain list, without the group names.

![The core's menu, with each item's default](img/menu.svg)

The Pocket remembers every item for the next time, except Disk / buttons, which is a list of actions, and Floppy speed,
which goes back to Turbo drives each time you open the core. To go back to the defaults, use the Pocket's Reset all to
default.

### System

1. Reset. Restarts the X68000, as its reset button does. With a game from the list, the game's first two disks go back
   into the drives, so the game boots again from disk 1.

2. Disk / buttons. A list of actions. Pick one and it happens once; the item then shows (choose) again.

   - NMI. Presses the X68000's NMI (interrupt) switch.
   - Power button. Presses the X68000's power switch. What happens next is up to the program running.
   - Eject FDD0, Eject FDD1. Takes the disk out of that drive. The automatic disk change does not fill a drive you
     emptied this way.
   - Inject SxSI driver. Writes the SxSI hard disk driver into the SRAM. See [Hard disks](#hard-disks).

3. CPU speed. Original (10 MHz), the default, runs the 68000 at the original's speed. Turbo (20 MHz) runs it twice as
   fast. Both keep the X68000's own video timing. See [Speed](#speed).

4. Visible memory. Auto, the default, or 1MB to 12MB. The X68000 reads the size of its main memory from a setting kept
   in the SRAM, which the SWITCH.X program changes. Auto leaves it to that setting. Any other value makes the X68000 see
   that size instead, without changing the SRAM.

### Disks

5. Floppy speed. How fast the floppy drives work: Turbo drives, XDF/DIM turbo, D88 turbo or Real. Turbo drives is the
   default, and the core starts with it every time: another setting lasts until you leave the core. See [Speed](#speed).

<a id="disk-change-sxsi-boot"></a>

6. Disk change / SxSI boot. Two settings in one list:

   | Setting | Disk change | SxSI driver at start |
   |---|---|---|
   | Auto, the default | Automatic | No |
   | Auto, SxSI boot | Automatic | Yes |
   | Manual | By hand | No |
   | Manual, SxSI boot | By hand | Yes |

   The disk change is described in [Floppy disks](#floppy-disks), the SxSI driver in [Hard disks](#hard-disks).

### Video

7. Video mode. Arcade fill, the default, shows every X68000 screen mode. In the 384 x 224 mode of arcade conversions
   such as Street Fighter II' and Final Fight it sends only the game's picture, which then fills the screen. Native sends
   the whole screen area in every mode, with the black border around those games. A mode with more frames a second than
   the Pocket's screen takes (above about 62) is slowed to about 62 frames a second so that it shows. Chase H.Q. and
   Heavy Nova use such modes.

   Arcade fill, original Hz and Native, original Hz keep the X68000's own rate in every mode. The Pocket then shows a
   black screen for those fast modes. Modes at or under 62 frames a second run the same with or without original Hz.

   To make the picture larger, use the Pocket's own Display Modes.

### Controls

<a id="pad-types"></a>

8. Joy1 type. The kind of controller the X68000 sees on joystick port 1:

   | Type | What it is |
   |---|---|
   | 2 Button | The standard X68000 joystick, the default |
   | MegaDrive 3 | A Mega Drive 3-button pad. Y is its C button |
   | Magical 6 | The 6-button pad that came with Garou Densetsu 2 |
   | Capcom 6 | Capcom's 6-button pad, as sold with some Street Fighter II games |
   | Double-DPad | Two D-pads, for games such as Crazy Climber. A, B, X and Y are the second D-pad |
   | CyberStick | The CyberStick (XE-1AP) analog controller |

   The CyberStick reads the left analog stick of the first controller, so it needs a Dock controller with sticks; the
   Pocket itself has none. Many games need the controller type set in their own configuration menu as well.

   Street Fighter II' Champion Edition is one. For its six attacks, set Joy1 type to Capcom 6. On the title screen press
   A, choose OPTION and set JOY1 MODE to CPSF, not CPSF-MD. Left on NORMAL, the game uses buttons 1 and 2 only.

   Most games use the standard joystick. Running some 600 X68000 games in MAME found these that read the port in
   another way. MAME ran them with a plain 2-button pad; the type below is the controller they look for.

   | Game | Joy1 type |
   |---|---|
   | Street Fighter II' Champion Edition | Capcom 6, with JOY1 MODE on CPSF (above) |
   | Super Street Fighter II | Capcom 6: it reads the port as Street Fighter II' does |
   | Libble Rabble, Crazy Climber | Double-DPad |
   | F-15 Strike Eagle II, Gunship, Group X, Knight Arms, Super Hang-On, Thunder Blade, Star Luster, Star Cruiser | CyberStick, probably: they read the port as an analog controller would |

9. Joy2 type. The same for joystick port 2. 2 Button is the default.

<a id="turbo"></a>

10. Turbo. Off, the default, or a turbo key, L or R, with a rate of 10, 15 or 30 presses a second. Hold the key and a
    fire button, and the button repeats. Let go of the key and it is a plain button again, so held presses and charged
    shots work as before. The key itself presses nothing.

    | Joy type | Buttons that repeat |
    |---|---|
    | 2 Button | A and B |
    | MegaDrive 3 | A, B and Y (its C) |
    | Double-DPad | Start and Select, its two buttons. On the first pad Select also shows the on-screen keyboard |
    | Magical 6, Capcom 6, CyberStick | None: L and R are buttons of those pads |

    The rate follows the game's own frames: it is exact at 60 frames a second, and a little slower in the X68000's 31
    kHz modes, which run at about 55. Each player's pad has its own turbo.

<a id="keyboard-pad-swap"></a>

11. Keyboard / pad swap. Two settings in one list. The first is how the keys of a USB keyboard through the Dock map to
    the X68000's keyboard: MiSTer (the default), JP Func., JP Pos., US Std or US Alt. These are the layouts of the MiSTer
    X68000 core, described in its keyboard layout sheet. The options that start with Swap also exchange players 1 and 2,
    with their types.

## Floppy disks

The core has two floppy drives, FDD0 and FDD1. It reads and writes these images, up to 2 MB each:

| Extension | What it is |
|---|---|
| `.xdf` | A plain copy of a 2HD disk |
| `.hdm` | The same, under another name |
| `.dim` | A 2HD disk with a small header |
| `.d88` | A disk image with the track and sector layout written out |

A game's set may mix `.xdf` and `.dim` images.

### The seven disk slots

A game from the list brings up to seven disks. The first two start in FDD0 and FDD1. The others are kept ready for the
automatic disk change. They do not appear in Core Settings, which loads into FDD0 and FDD1 only.

### The automatic disk change

With Disk change on Auto, the core changes disks the way you would. When the game ejects a disk and waits with the
drive empty, the core puts in the game's next disk from its set: the first disk, going round the set from the last one
put in, that is in neither drive. It waits until the drive's motor has been off for a second, or the drive has been
empty for five seconds. At a disk prompt the next disk usually goes in within about three seconds.

The core does not change a disk while the Pocket's menu is open or while the game is reading or writing.

A game of two disks has nothing to change: both are in the drives from the start. Street Fighter II' Champion Edition
and A-Jax, with three or four disks, reach their fights and stages with every change made by the core.

### Changing disks by hand

You can load any disk into FDD0 or FDD1 from Core Settings at any time, with Disk change on Auto or Manual. The drive
takes the disk you load. On Auto, the automatic change then goes on from there with the rest of the set.

On Manual the core never changes a disk: the game waits at its prompt until you load the disk it asks for. Load it into
the drive the game reads. Some games take a later disk in drive 0, not drive 1: Street Fighter II' Champion Edition and
A-Jax read their third disk from FDD0.

### Writes go to the card

When a program writes to a floppy, the core writes the changed sectors back into the image file on the SD card, a
moment after the write. There is no separate save step. Keep a copy of a game's original images if you want to start
again from them.

Wait a few seconds after a game saves before you load another disk into the same drive. A sector still waiting to be
written when you change the disk is lost from the old disk. The new disk is never written by mistake.

## Hard disks

The core takes one SASI hard disk, as a `.hdf` image, and one SxSI hard disk, as a `.hds` image. Load them from Core
Settings with SASI HD and SxSI HD. A blank image needs formatting from Human68k with `FORMAT.X` before use.

### SASI

Loading a SASI image restarts the X68000. Human68k uses the SASI disk only when the SRAM says how many there are: run
`SWITCH.X` and set HD_MAX to the number of SASI disks, 1 here. The setting is kept in the SRAM, which the Pocket saves
at Quit. After the next start the disk shows as a drive with no further step.

Human68k 3.02 on a SASI disk was tested on a Pocket: formatted, files copied and still there after a restart.

Load a hard disk image and a floppy at least a second apart. Two loads closer together can give the floppy the wrong
size.

### SxSI

An SxSI disk needs the SxSI driver, a small program the core writes into the SRAM. Inject SxSI driver, in Disk /
buttons, writes it once. The SxSI boot choices of [Disk change / SxSI boot](#disk-change-sxsi-boot) write it each
time the core starts. The driver stays in the SRAM and goes into `sram.sav` at Quit with the rest of the SRAM.

SxSI hard disks have not been tested on a Pocket yet.

## Saves

| Save | Where it goes |
|---|---|
| Anything a program writes to a floppy | Straight into that disk's image on the SD card |
| Anything a program writes to a hard disk | Straight into the `.hdf` or `.hds` image |
| The X68000's battery-backed SRAM: its settings, such as the memory size and HD_MAX, and the SxSI driver | `Saves/x68000/common/sram.sav` |

The Pocket loads `sram.sav` before the core starts and writes it back when you choose Quit. Changes to the SRAM since
the core started are lost if you switch the Pocket off without Quit. The core has no sleep mode and no save states.

There is no Load SRAM or Save SRAM in the menu: the SRAM is loaded and saved by itself. A `.ram` SRAM file from the
MiSTer X68000 core has the same byte layout, so it can be renamed to `sram.sav`; this has not been tried with a file
made on MiSTer.

## Speed

### CPU speed

The X68000's 68000 runs at 10 MHz. Turbo (20 MHz) runs it twice as fast. A faster processor gets more work done in
each frame, so a game that slows down in busy scenes slows down less. The video timing stays the X68000's own with both
choices.

### Floppy speed

| Setting | `.xdf`, `.dim`, `.hdm` | `.d88` |
|---|---|---|
| Turbo drives, the default | Fast | Twice the real speed |
| XDF/DIM turbo | Fast | The real drive's rotation |
| D88 turbo | The real drive's head moves and data rate | Twice the real speed |
| Real | The real drive's head moves and data rate | The real drive's rotation, 360 rpm |

Fast means no waits at all: the data arrives as soon as the program asks. At Real a `.xdf` or `.dim` image still does
not wait for the disk to turn, which a real drive does.

The difference shows most with `.d88` images. Akumajou Dracula from `.d88` images takes about 30 to 40 seconds to start
at the default, and clearly longer at Real.

The hard disks have no speed setting.

## Things a game does that look like faults

A game that loads from a `.d88` image at Real speed plays its music over a black screen for a long time before the game
appears. It is still loading. Turbo drives shortens the wait.

Akumajou Dracula plays music on a black screen if only its first disk is in. It needs disk 2 in FDD1 from the start.
From the game list that is already so.

Parodius Da! does not start with a joystick button. It starts with F1, which the Start button sends.

Phalanx confirms its menu with button 2 (B), not with button 1.

After Burner takes no digital joystick. Use the pad as a mouse, or a CyberStick.

Street Fighter II' Champion Edition and A-Jax ask for their third disk in drive 0. With Disk change on Manual, load it
into FDD0.

Right after Reset, drive 1 stays empty for about a second while the core puts the second disk back. A game that reads
drive 1 at once may say the drive is not ready, then read it on the next try.

The X68000 restarts when you load a SASI hard disk image. The restart is how it sees the new disk.

With Video mode on either of the original Hz settings, Chase H.Q. and Heavy Nova show a black screen after their title
text. Their screen modes are faster than the Pocket's screen. Arcade fill, the default, and Native show them.

## When something goes wrong

| What you see | What to check |
|---|---|
| The game is not in the list | The game's folder is inside `Assets/x68000/common/`, and the plugin or `make_instances.py` was run after it was put there |
| The Pocket says a file is missing | `boot.rom` is in `Assets/x68000/common/`, with that name |
| The game boots the wrong disk | The boot disk comes first in name order. Rename the files so that disk 1 sorts first, and run the plugin or `make_instances.py` again |
| The core started with no game, a disk is in FDD0, and nothing happens | Choose Reset |
| The game waits for a disk that never comes | Disk change is on Auto, and the game was started from the list. A game of more than seven disks needs its extra disks loaded by hand. On Manual, load the disk the game asks for into the drive it reads |
| A fast game shows a black screen | Video mode is on Arcade fill or Native, not on an original Hz setting |
| The hard disk has no drive letter | HD_MAX is set with `SWITCH.X`, and the core was left with Quit after setting it |
| A setting kept in the SRAM is gone | The core was left without Quit. See [Saves](#saves) |
| A D88 game takes a very long time to start | Floppy speed is on Turbo drives or D88 turbo |

For anything else, open an issue at [github.com/uniplexed/milliex68000](https://github.com/uniplexed/milliex68000/issues)
and say which version, game, disk files and settings.
