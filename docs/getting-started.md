# Getting started: from an empty SD card to a game

You need a Pocket with its SD card, the X68000's `boot.rom` and your own disk images. MillieX68000 ships no ROM, operating
system or disk.

## 1. Install the core

1. Download `uniplexed.MillieX68000_<version>.zip` from [Releases](https://github.com/uniplexed/milliex68000/releases).
2. Unzip it to the root of the SD card, merging folders.

The core goes to `Cores/uniplexed.MillieX68000/`.

## 2. Add boot.rom

Put `boot.rom` in `Assets/x68000/common/` (create the folder if it is not there). It is the X68000's IPL and character
ROM in one file of 1,048,576 bytes, the same file the MiSTer X68000 core uses. The core loads it by that name.

## 3. Add a game

Each game is a folder of floppy images in `Assets/x68000/common/`, named as you like. The images can be `.xdf`, `.dim`,
`.hdm` or `.d88`:

    Assets/x68000/common/
        boot.rom
        Akumajou Dracula/
            Disk 1.xdf
            Disk 2.xdf
        Gradius/
            Gradius.dim

Name the disks so that disk 1 sorts first. If the first disk by name does not boot, the game list puts one that does
first.

## 4. Write the game list

The Pocket lists a game only when it has an entry for it, a small JSON file, one per game folder.

With pupdate or Pocket Sync, add the plugin `https://github.com/uniplexed/milliex68000-games-plugin` and run it with
the card selected. pupdate's "Update All" runs it too.

Without those apps, run `make_instances.py`, attached to each release. It needs Python 3 (on Windows the command may be
`py`). With the card in a computer:

    python make_instances.py <card root>

The entries go to `Assets/x68000/uniplexed.MillieX68000/`. Run the plugin or the script again after adding games.

## 5. Play

On the Pocket open openFPGA, then Computer, then X68000, and pick a game. The core loads `boot.rom` and the game's disks,
and the X68000 boots from the first drive. When the game asks for its next disk, the core puts it in.

If the X68000 shows its IPL screen asking for a disk, the game's first disk does not boot: check the order of the disks
in the folder.

To leave, open the Pocket's menu and choose Quit.

## More

- [Manual](manual.md): every file, the menu, the controls, saves and problems.
- [Compatibility](compatibility.md): the games tried on a Pocket.
