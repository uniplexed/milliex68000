# SPDX-License-Identifier: GPL-3.0-or-later
"""The core's icon, from the project's logo: python tools/make_icon.py --selftest

icon_bytes() is the file icon.bin of the core folder, in Analogue's format (packaging-a-core, "Graphical Asset
Formats"): 36 x 36 pixels of 16 bits, brightness in the upper 8 bits (fully on is 0xFF00), stored rotated 90 degrees
counter-clockwise, the brightness byte first in the file. On the Pocket's light menu fully on is dark ink and 0 is the
menu's own background, so a dark mark takes a high value. The openFPGA library draws its author icon from this file.

The pixels come from docs/logo/milliex68000.svg, which is 36 x 36 one-pixel rects, so the icon and the logo stay one
picture. After NeoMillie's tools/make_icon.py.
"""
import pathlib
import re
import sys

SIZE = 36
LOGO = pathlib.Path(__file__).resolve().parent.parent / "docs" / "logo" / "milliex68000.svg"
# Brightness of each logo colour; anything the logo does not paint is 0
LEVEL = {
    "#2b2320": 255,   # outline
    "#fbf4e6": 30,    # Millie's cream fur, faint
    "#c9a578": 120,   # tan ears
    "#a8855c": 175,   # ear strands
    "#ffffff": 0,     # eye glint
    "#e8818f": 145,   # tongue
    "#3a3a44": 225,   # harness
    "#c5c9d0": 60,    # the X68000's light top
    "#8d939c": 150,   # the X68000's grey towers
    "#6cc36c": 0,     # the X68000's power light
}
RECT = re.compile(r'<rect x="(\d+)" y="(\d+)" width="(\d+)" height="(\d+)" fill="(#[0-9a-f]{6})"')


def pixels(svg=None):
    """Rows of brightness values, top to bottom, not yet rotated."""
    rows = [[0] * SIZE for _ in range(SIZE)]
    for x, y, w, h, fill in RECT.findall(svg if svg is not None else LOGO.read_text()):
        x, y, w, h = int(x), int(y), int(w), int(h)
        for j in range(y, y + h):
            for i in range(x, x + w):
                rows[j][i] = LEVEL[fill]
    return rows


def icon_bytes(svg=None):
    """The 2,592 bytes of icon.bin."""
    rows = pixels(svg)
    out = bytearray()
    for y in range(SIZE):               # rotated 90 degrees counter-clockwise: new (x, y) is old (SIZE-1-y, x)
        for x in range(SIZE):
            out += bytes((rows[x][SIZE - 1 - y], 0))
    return bytes(out)


def selfcheck():
    svg = LOGO.read_text()
    assert 'viewBox="0 0 36 36"' in svg
    assert len(RECT.findall(svg)) == svg.count("<rect"), "a rect the pattern does not read"
    icon = icon_bytes(svg)
    assert len(icon) == SIZE * SIZE * 2 == 2592
    # one painted pixel at (x=5, y=2) lands, rotated counter-clockwise, at x = 2, y = SIZE-1-5
    one = icon_bytes('<rect x="5" y="2" width="1" height="1" fill="#2b2320"/>')
    assert one[((SIZE - 1 - 5) * SIZE + 2) * 2] == 255 and sum(one) == 255
    assert any(icon[0::2]) and not any(icon[1::2])


def main(argv):
    if argv != ["--selftest"]:
        sys.exit("usage: make_icon.py --selftest")
    selfcheck()
    print("make_icon: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
