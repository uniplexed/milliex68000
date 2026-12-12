# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.

"""The documentation's diagrams, drawn the way NeoMillie's are:
docs/img/parts.svg (docs/architecture.md: the core's parts and what passes between them),
docs/memory-layout.svg (README: which Pocket chip holds each of the X68000's memories) and
docs/memory-components.svg (README: which memory each part of the machine uses).

    python tools/make_diagrams.py
"""
import html
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
W, GAP, M = 980, 14, 14          # width, gap between boxes, margin
STYLE = """svg{font-family:system-ui,-apple-system,"Segoe UI",Helvetica,Arial,sans-serif}
.bg{fill:#fbfaf7}.t{font-size:14px;font-weight:600;fill:#24231f}.s{font-size:12px;fill:#62605a}
.band{font-size:11.5px;font-weight:700;letter-spacing:.09em;fill:#62605a}
.box{stroke:#c9c6bc;stroke-width:1}.a{stroke:#85837c;stroke-width:1.4;fill:none}.ah{fill:#85837c}
.host{fill:#ececea}.cd{fill:#e3ecf8}.con{fill:#e3f1e5}.out{fill:#f7ead9}.mem{fill:#eee6f4}
.dot{fill:#7a5c94}.grid{stroke:#e2dfd6;stroke-width:1}
@media (prefers-color-scheme:dark){
.bg{fill:#1c1b19}.t{fill:#ecebe6}.s,.band{fill:#a3a19a}.box{stroke:#4a4944}.a{stroke:#8f8d86}.ah{fill:#8f8d86}
.host{fill:#2c2c2a}.cd{fill:#22303f}.con{fill:#22362a}.out{fill:#3c3020}.mem{fill:#33283a}
.dot{fill:#c3a6dc}.grid{stroke:#34332f}
}"""


class Diagram:
    def __init__(self, title, desc):
        self.title, self.desc, self.parts, self.y = title, desc, [], 12
        self.pos = {}

    def row(self, band, boxes, h=92):
        """boxes: (key, class, title, lines). They share the width."""
        self.parts.append(f'<text class="band" x="{M}" y="{self.y + 12}">{html.escape(band)}</text>')
        y = self.y + 22
        w = (W - 2 * M - GAP * (len(boxes) - 1)) / len(boxes)
        for i, (key, cls, title, lines) in enumerate(boxes):
            x = M + i * (w + GAP)
            self.pos[key] = (x, y, w, h)
            self.parts.append(f'<rect class="box {cls}" x="{x:.0f}" y="{y}" width="{w:.0f}" height="{h}" rx="8"/>'
                              f'<text class="t" x="{x + 13:.0f}" y="{y + 24}">{html.escape(title)}</text>'
                              + "".join(f'<text class="s" x="{x + 13:.0f}" y="{y + 43 + 16 * n}">{html.escape(l)}</text>'
                                        for n, l in enumerate(lines)))
        self.y = y + h + 26

    def right(self, a, b):
        """From a's right edge to b's left edge, a and b side by side in one row."""
        ax, ay, aw, ah = self.pos[a]; bx, by, _, bh = self.pos[b]
        self.arrow(f"M{ax + aw:.0f} {ay + ah / 2:.0f} L{bx - 2:.0f} {by + bh / 2:.0f}")

    def left(self, a, b):
        """From a's left edge to b's right edge, b to the left of a in one row."""
        ax, ay, _, ah = self.pos[a]; bx, by, bw, bh = self.pos[b]
        self.arrow(f"M{ax:.0f} {ay + ah / 2:.0f} L{bx + bw + 2:.0f} {by + bh / 2:.0f}")

    def down(self, a, b, x=None, x2=None, dy=10, label=None, side="right"):
        """From a's bottom to b's top, a row or more below. x: where it leaves a (its middle unless given); x2:
        where it enters b (straight below x unless given). A bend runs dy below a. The label sits beside the
        stretch that enters b, on the side asked."""
        ax, ay, aw, ah = self.pos[a]; bx, by, bw, _ = self.pos[b]
        x1 = ax + aw / 2 if x is None else x
        x2 = x1 if x2 is None else x2
        y1, y2, mid = ay + ah, by - 2, ay + ah + dy
        bent = abs(x1 - x2) >= 1
        self.arrow(f"M{x1:.0f} {y1} L{x1:.0f} {mid} L{x2:.0f} {mid} L{x2:.0f} {y2}" if bent
                   else f"M{x1:.0f} {y1} L{x2:.0f} {y2}")
        if label:
            ly = (mid + y2) / 2 + 4 if bent else y1 + 20
            lx, anchor = (x2 + 7, "start") if side == "right" else (x2 - 7, "end")
            self.parts.append(f'<text class="s" x="{lx:.0f}" y="{ly:.0f}" text-anchor="{anchor}">'
                              f'{html.escape(label)}</text>')

    def centre(self, key):
        x, _, w, _ = self.pos[key]
        return x + w / 2

    def arrow(self, d):
        self.parts.append(f'<path class="a" marker-end="url(#ah)" d="{d}"/>')

    def svg(self):
        h = self.y
        return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {h}" width="{W}" role="img">\n'
                f'<title>{html.escape(self.title)}</title>\n<desc>{html.escape(self.desc)}</desc>\n<style>\n{STYLE}\n</style>\n'
                '<defs><marker id="ah" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto">'
                '<path class="ah" d="M0 0 L10 5 L0 10 z"/></marker></defs>\n'
                f'<rect class="bg" width="{W}" height="{h}"/>\n' + "\n".join(self.parts) + "\n</svg>\n")


CHIPS = [   # (key, title, size, what the core keeps there)
    ("p0", "PSRAM 0", "16 MB", ["main RAM, 12 MB", "IPL and character ROM", "(boot.rom), 1 MB"]),
    ("sd", "SDRAM", "64 MB", ["graphics RAM, 512 KB", "floppy track buffers"]),
    ("p1", "PSRAM 1", "16 MB", ["text RAM, 512 KB,", "read in bursts"]),
    ("fp", "Inside the FPGA", "", ["sprites, palettes, the", "16 KB battery SRAM,", "sound tables"]),
    ("sr", "SRAM", "256 KB", ["not used"]),
]


def parts():
    d = Diagram("The parts of MillieX68000",
                "The Pocket's side, the disk drives, the X68000 and the memory chips, and what passes between them.")
    d.row("THE POCKET", [
        ("sd", "host", "SD card", ["boot.rom, floppy and hard", "disk images, sram.sav"]),
        ("os", "host", "Pocket system", ["reads files, shows the menu,", "writes sram.sav on Quit"]),
        ("ld", "host", "Loader and settings", ["each menu item as a register;", "disk sectors 512 bytes at a time"]),
    ], h=78)
    d.right("sd", "os"); d.right("os", "ld")
    d.row("THE DRIVES", [
        ("fdc", "cd", "Floppy controller", ["one uPD72065 at sector level:", "D88, XDF, DIM, HDM; real", "or turbo speed"]),
        ("hd", "cd", "Hard disks", ["SASI and SxSI, a sector", "at a time"]),
        ("swap", "cd", "Disk change", ["when a game ejects a disk", "and waits, puts in its next", "one"]),
    ])
    d.down("ld", "swap", x=d.centre("swap"), label="the game's disks")
    d.left("swap", "hd"); d.left("hd", "fdc")
    d.row("THE X68000", [
        ("cpu", "con", "68000", ["runs IPL, Human68k and", "the game; 10 MHz, or", "about 20 by turbo"]),
        ("dma", "con", "DMA", ["HD63450, four channels", "on one engine: disk", "transfers, ADPCM"]),
        ("vid", "con", "Video", ["CRTC, graphics and text", "layers, sprites, palette"]),
        ("pic", "out", "Picture out", ["Arcade fill or Native;", "fast modes slowed to", "about 62 Hz"]),
        ("snd", "con", "Sound", ["YM2151 FM (jt51) and", "MSM6258 ADPCM"]),
        ("aud", "out", "Sound out", ["62.5 kHz mix resampled", "to the Pocket's 48 kHz"]),
    ], h=108)
    d.down("fdc", "dma", x=d.centre("fdc"), x2=d.centre("dma"), label="sectors")
    d.right("vid", "pic"); d.right("snd", "aud")
    d.row("MEMORY", [("ctl", "mem", "Memory controllers",
                      ["one per chip; the picture's line fetches are planned so a scanline never misses its data"])], h=56)
    d.row("", [(k, "mem", f"{t}, {s}" if s else t, lines) for k, t, s, lines in CHIPS], h=92)
    for key in ("cpu", "dma", "vid"):
        d.down(key, "ctl")
    for key, *_ in CHIPS[:4]:
        d.down("ctl", key, x=d.centre(key))
    return d.svg()


ADDRESSES = [   # (X68000 address range, what, chip key), in address order
    ("$000000-$BFFFFF", "main RAM, 12 MB", "p0"),
    ("$C00000-$DFFFFF", "graphics RAM, 512 KB", "sd"),
    ("$E00000-$E7FFFF", "text RAM, 512 KB", "p1"),
    ("$E82000-$E823FF", "palettes", "fp"),
    ("$EB0000-$EBFFFF", "sprites and background", "fp"),
    ("$ED0000-$ED3FFF", "battery SRAM, 16 KB", "fp"),
    ("$F00000-$FBFFFF", "character ROM", "p0"),
    ("$FE0000-$FFFFFF", "IPL ROM", "p0"),
]


def memory_layout():
    """The X68000's map on the left, the Pocket's chips in a column on the right, one lane per chip between them."""
    d = Diagram("Memory layout of MillieX68000",
                "Which chip of the Analogue Pocket holds each of the X68000's memories, with its address in the X68000's map.")
    y0, mapw, rowh = d.y + 22, 380, 34
    cx0, cw = 620, W - M - 620
    d.parts.append(f'<text class="band" x="{M}" y="{d.y + 12}">THE X68000&#8217;S MEMORY MAP</text>'
                   f'<text class="band" x="{cx0}" y="{d.y + 12}">THE POCKET&#8217;S MEMORY CHIPS</text>')
    chip_y, cy = {}, y0
    for k, t, s, lines in CHIPS:          # the chips' column
        h = 34 + 16 * len(lines)
        title = f"{t}, {s}" if s else t
        d.parts.append(f'<rect class="box mem" x="{cx0}" y="{cy}" width="{cw}" height="{h}" rx="8"/>'
                       f'<text class="t" x="{cx0 + 13}" y="{cy + 22}">{html.escape(title)}</text>'
                       + "".join(f'<text class="s" x="{cx0 + 13}" y="{cy + 40 + 16 * n}">{html.escape(l)}</text>'
                                 for n, l in enumerate(lines)))
        chip_y[k] = cy + 17
        cy += h + 12
    lanes = {k: mapw + M + 40 + 34 * n for n, (k, *_) in enumerate(CHIPS)}
    for n, (addr, what, chip) in enumerate(ADDRESSES):
        ry = y0 + n * rowh
        d.parts.append(f'<rect class="box host" x="{M}" y="{ry}" width="{mapw}" height="26" rx="5"/>'
                       f'<text class="s" x="{M + 10}" y="{ry + 17}" style="font-family:ui-monospace,Consolas,monospace">{addr}</text>'
                       f'<text class="t" x="{M + 150}" y="{ry + 18}" style="font-size:13px">{html.escape(what)}</text>')
        lx = lanes[chip]
        d.arrow(f"M{M + mapw} {ry + 13} L{lx} {ry + 13} L{lx} {chip_y[chip]} L{cx0 - 2} {chip_y[chip]}")
    d.y = max(cy, y0 + len(ADDRESSES) * rowh) + 14
    return d.svg()


USERS = [   # (part of the machine, the chips it uses)
    ("68000", "p0 sd p1 fp"),
    ("DMA (disk and ADPCM transfers)", "p0 sd p1 fp"),
    ("Video: graphics layers", "sd"),
    ("Video: text layer and raster copy", "p1"),
    ("Video: sprites, background, palettes", "fp"),
    ("Floppy controller", "sd fp"),
    ("Sound (YM2151, ADPCM)", "fp"),
    ("Battery SRAM, kept as sram.sav", "fp"),
    ("Loader: boot.rom at start", "p0"),
]


def memory_components():
    d = Diagram("The X68000's parts and the Pocket memories they use",
                "For each part of the machine, the memory chips of the Pocket it reads or writes.")
    names = [(k, t) for k, t, _, _ in CHIPS[:4]]
    x0, cw, y = 360, (W - 360 - M) / len(names), d.y
    for n, (k, t) in enumerate(names):
        d.parts.append(f'<text class="t" x="{x0 + cw * n + cw / 2:.0f}" y="{y + 18}" text-anchor="middle">{html.escape(t)}</text>')
    y += 34
    for r, (part, chips) in enumerate(USERS):
        ry = y + r * 32
        d.parts.append(f'<line class="grid" x1="{M}" y1="{ry + 31}" x2="{W - M}" y2="{ry + 31}"/>'
                       f'<text class="s" x="{M + 4}" y="{ry + 21}" style="font-size:13px">{html.escape(part)}</text>')
        for n, (k, _) in enumerate(names):
            if k in chips.split():
                d.parts.append(f'<circle class="dot" cx="{x0 + cw * n + cw / 2:.0f}" cy="{ry + 16}" r="7"/>')
    d.y = y + len(USERS) * 32 + 16
    return d.svg()


def main():
    out = ROOT / "docs"
    for name, svg in (("img/parts.svg", parts()), ("memory-layout.svg", memory_layout()),
                      ("memory-components.svg", memory_components())):
        (out / name).write_text(svg, encoding="utf-8", newline="\n")
        print(out / name, len(svg), "bytes")


if __name__ == "__main__":
    main()
