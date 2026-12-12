# SPDX-License-Identifier: GPL-3.0-or-later
"""Write rtl/pocket/audio_resample.hex: the coefficients of the 62.5 kHz to 48 kHz polyphase filter.

96 phases x 32 taps, a sinc cut at 22.5 kHz under a Kaiser window (beta 8). The window is evaluated at the same
continuous position as the sinc: a window per tap index is a staircase and leaves the images only 39 dB down.
Response of these numbers: 0.01 dB down at 18 kHz, 0.7 dB at 20 kHz, images into 0-20 kHz at least 82 dB down.
18-bit two's complement, unity = 2**17, every phase sums to exactly unity. Address = phase * 32 + tap; tap 0 weighs
the oldest of the 32 samples."""
import math
import pathlib

FS, PHASES, TAPS, FC, BETA, ONE = 62500, 96, 32, 22500.0, 8.0, 1 << 17


def i0(x):
    term = total = 1.0
    for k in range(1, 40):
        term *= (x / (2 * k)) ** 2
        total += term
    return total


def table():
    rows = []
    for phase in range(PHASES):
        h = []
        for tap in range(TAPS):
            t = tap - (TAPS // 2 - 1) - phase / PHASES     # input periods from the output instant
            a = 2 * FC / FS * t
            sinc = 1.0 if a == 0 else math.sin(math.pi * a) / (math.pi * a)
            h.append(sinc * i0(BETA * math.sqrt(max(0.0, 1 - (t / (TAPS / 2)) ** 2))) / i0(BETA))
        total = sum(h)
        q = [round(v / total * ONE) for v in h]
        q[q.index(max(q))] += ONE - sum(q)
        assert max(abs(v) for v in q) < ONE and sum(abs(v) for v in q) < 4 * ONE   # 18 bits; the 36-bit sum holds
        rows.append(q)
    return rows


if __name__ == "__main__":
    out = pathlib.Path(__file__).resolve().parents[1] / "rtl/pocket/audio_resample.hex"
    out.write_text("".join("%05x\n" % (v & 0x3FFFF) for row in table() for v in row), newline="\n")
    print(out)
