# Compatibility

## What has been tested

All on one Pocket. "Build" is the version a row was run on.

### Games

| Game | Setting | Result | Build |
|---|---|---|---|
| Street Fighter II' Champion Edition | Defaults | Plays from the game list to the fights, with every disk change made by the core. Fills the screen with Arcade fill | 0.5.1 |
| Street Fighter II' Champion Edition | Joy1 type Capcom 6, JOY1 MODE on CPSF in the game | All six attacks | 0.5.1 |
| Akumajou Dracula | Defaults | Plays from the list, disk 2 read from the second drive. Also as D88 images | 0.5.0 |
| A-Jax | Defaults | Reaches the first stage with no menu use | 0.5.0 |
| Chase H.Q. | Defaults | Plays; its fast screen mode is slowed to about 62 Hz so the Pocket shows it | 0.5.1 |
| Heavy Nova | Defaults | Plays | 0.5.0 |
| Gradius, Gradius II, Salamander, Nemesis '90 Kai, Detana!! TwinBee | Defaults | Play | 0.5.0 |
| Parodius Da! | Defaults | Plays. It starts with F1, which the Start button sends | 0.5.0 |
| Cotton, Strider Hiryu | Defaults | Play | 0.5.0 |
| Phalanx | Defaults | Plays from the list; the System disk goes first by itself. The menu takes button 2 | 0.5.1 |
| R-Type | Defaults | Starts and plays. The ship fires for as long as the button is held | 0.5.1 |
| Konami Music Disk | Defaults | Plays its FM music | 0.5.0 |
| SimCity | Pad as mouse | Plays | 0.5.0 |
| After Burner | Pad as mouse | Plays; the game takes no digital joystick | 0.5.0 |
| Lemmings | Defaults | Plays | 0.5.0 |
| Human68k 3.02 on a SASI hard disk | SASI image in Core Settings | Formatted, files copied and read back after a restart, the SRAM keeping the disk settings | 0.5.0 |

Writes to XDF and D88 floppy images, the SRAM save and a manual disk change were checked by comparing the files on the
card byte for byte.

### Games that look for another controller

Most games read the standard 2-button joystick. Running some 600 X68000 games in MAME found about 30 that read the
joystick port another way: they look for a Mega Drive, Capcom or Magical pad, the CyberStick, or two D-pads. They all
start with the default 2 Button. The [manual](manual.md#pad-types) has the table of which type to pick for each.

Every hardware run is in [hw-tests.md](hw-tests.md). Known issues are in the [README](../README.md).

### boot.rom

The core takes the `boot.rom` of the MiSTer X68000 core: the IPL and the character ROM in one file of 1,048,576 bytes.
Every test above ran with it.
