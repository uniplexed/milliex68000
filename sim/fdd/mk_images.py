# SPDX-License-Identifier: GPL-3.0-or-later
# Test images for the floppy testbench, written as one decimal byte per line (easy to read from
# VHDL-93 textio), deterministic.
#   test.xdf : 2HD 8 x 1024, only the first 4 cylinders present (the rest reads as 0)
#   odd.d88  : 2HD D88 of 3 tracks; track 1 (C0 H1) holds odd sectors: mixed N, a deleted sector,
#              an ID CRC error, a data CRC error, a size/N mismatch, two sectors whose ID says
#              N=2 but which hold 256 bytes (one deleted), and a bad-CRC ID holding another C
#   test.d88 : 2HD D88, 77 cylinders x 2 heads x 8 sectors x 1024 bytes; C5 H0 holds sectors 1-4
#              of 256 bytes (N=1), sector 5 deleted, sector 6 with a data CRC error
# python mk_images.py <out_dir>
import os
import struct
import sys


def pat(c, h, r, i):
    return (c * 7 + h * 13 + r * 29 + i) & 0xFF


def xdf():
    img = bytearray()
    for c in range(4):
        for h in range(2):
            for r in range(1, 9):
                img += bytes(pat(c, h, r, i) for i in range(1024))
    return img


# (C,H,R,N, deleted, status, size)
ODD = [
    (0, 1, 1, 3, 0x00, 0x00, 1024),
    (0, 1, 2, 1, 0x00, 0x00, 256),     # mixed size
    (0, 1, 3, 2, 0x10, 0x00, 512),     # deleted data
    (0, 1, 4, 2, 0x00, 0xA0, 512),     # ID CRC error
    (0, 1, 5, 2, 0x00, 0xB0, 512),     # data CRC error
    (0, 1, 6, 2, 0x00, 0x00, 300),     # data size does not match N
    (0, 1, 7, 2, 0x00, 0x00, 512),
    (0, 1, 8, 2, 0x00, 0x00, 256),     # ID N=2, data stored as N=1 (read past the data)
    (0, 1, 9, 2, 0x10, 0x00, 256),     # the same, deleted
    (5, 1, 10, 2, 0x00, 0xA0, 512),    # ID CRC error whose (unreliable) C differs from the track's
]


def d88(tracks):
    body = bytearray()
    offs = [0] * 164
    for t in sorted(tracks):
        offs[t] = 0x2B0 + len(body)
        secs = tracks[t]
        for (c, h, r, n, dl, st, sz) in secs:
            body += struct.pack("<4BHBBB5xH", c, h, r, n, len(secs), 0, dl, st, sz)
            body += bytes(pat(c, h, r, i) for i in range(sz))
    hdr = bytearray(b"PROTO".ljust(17, b"\0")) + bytes(9) + bytes([0x00, 0x20])
    hdr += struct.pack("<I", 0x2B0 + len(body))
    hdr += b"".join(struct.pack("<I", o) for o in offs)
    assert len(hdr) == 0x2B0
    return hdr + body


def odd_d88():
    return d88({0: [(0, 0, r, 3, 0, 0, 1024) for r in range(1, 9)],
                1: ODD,
                2: [(1, 0, r, 3, 0, 0, 1024) for r in range(1, 9)]})


def test_d88():
    tracks = {}
    for c in range(77):
        for h in range(2):
            tracks[c * 2 + h] = [(c, h, r, 3, 0, 0, 1024) for r in range(1, 9)]
    tracks[10] = ([(5, 0, r, 1, 0, 0, 256) for r in range(1, 5)] +
                  [(5, 0, 5, 3, 0x10, 0, 1024), (5, 0, 6, 3, 0, 0xB0, 1024),
                   (5, 0, 7, 3, 0, 0, 1024), (5, 0, 8, 3, 0, 0, 1024)])
    return d88(tracks)


def write(out, name, img):
    with open(os.path.join(out, name + ".txt"), "w") as f:
        f.write("%d\n" % len(img))
        f.write("\n".join(str(b) for b in img))
        f.write("\n")


if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    write(out, "test.xdf", xdf())
    write(out, "odd.d88", odd_d88())
    write(out, "test.d88", test_d88())
