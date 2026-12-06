# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.

"""PLL settings and checks for the Pocket's 74.25 MHz reference (after NeoMillie's tools/pll_calc.py).

usage: python tools/pll_calc.py [--qsf revision.qsf] [--words words.svh]
  1. Search: one PLL giving 80.000 and 40.000 MHz exactly plus an SDRAM clock within 96.67 MHz +-0.5% (the range
     sim/mem passed at)? Prints the candidates; with none, the integer settings of a second PLL for the SDRAM clock.
  2. Check the PLL files the build compiles (exit 1 on any failure). The files come from the revision's qsf
     (default synth/x68000/x68000.qsf, its `source` lines and QIP files followed), so the check fails if the build
     names upstream's x68k_video_clock.sv or pll_native.v instead of the rtl/pocket copies:
     - x68k_video_clock.sv: the rtl/pocket copy, which includes x68k_video_words.svh and defines no word of its own;
     - its words (or the --words file): per video family, 74.25 x (M + K/2^32) / C within 1 ppm of upstream's 50 MHz
       result (69.552 / 38.864 / 50.350 / 75.249 MHz), physical VCO (x pll_vco_div of the compiled pll_native.v) in
       range;
     - pll_native.v: the rtl/pocket copy; its power-up configuration has a VCO in range;
     - pll_core_0002.v: 80, 40, 40 (+90 degrees), 80 MHz exactly, the last one's phase (PSRAM1's chip clock) within
       5 ps of a whole number of 640 MHz VCO phase steps (VCO/8), the SDRAM clock in range (frequencies as
       declared; the counters are Quartus's).
Limits: Cyclone V Device Datasheet (683801, 2023.05.23), table 31 "PLL Specifications", -C8 speed grade:
fVCO 600-1300 MHz (footnote 53: the VCO before the post divider; Quartus reports it divided by pll_vco_div),
fOUT 460 MHz, fINPFD 5-325 MHz (integer), fFINPFD 50-160 MHz (fractional).
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
REF = 74.25e6
VCO_MIN, VCO_MAX = 600e6, 1300e6
FOUT_MAX = 460e6
PFD_INT = (5e6, 325e6)
PFD_FRAC = (50e6, 160e6)
SD_TARGET, SD_TOL = 96.67e6, 0.005
# upstream rtl/VIDEO/x68k_video_clock.sv for its 50 MHz reference: family -> (M, K, C)
UPSTREAM = {0: (11, 551123331, 8), 1: (12, 1874158801, 16), 2: (8, 240518169, 8), 3: (12, 170864107, 8)}
UPSTREAM_MHZ = {0: 69.552, 1: 38.864, 2: 50.350, 3: 75.249}
fails = 0


def report(ok, msg):
    global fails
    fails += not ok
    print(("ok   " if ok else "FAIL ") + msg)


def search():
    """Single PLL: VCO = 80 MHz x C0 (40 MHz is C0 x 2), SDRAM = VCO / C3, over both post dividers."""
    hits = []
    for div in (1, 2):
        for c0 in range(1, 257):
            vco = 80e6 * c0                          # after the post divider, what the counters see
            if not VCO_MIN <= vco * div <= VCO_MAX:
                continue
            for c3 in range(1, 513):
                f = vco / c3
                if abs(f / SD_TARGET - 1) <= SD_TOL:
                    hits.append((div, c0, c3, f))
    print("one PLL for 80 / 40 / SDRAM:", hits or "none")
    best = None
    for n in range(1, 16):
        if not PFD_INT[0] <= REF / n <= PFD_INT[1]:
            continue
        for m in range(1, 513):
            if not VCO_MIN <= REF * m / n <= VCO_MAX:
                continue
            for c in range(1, 513):
                f = REF * m / n / c
                if abs(f / SD_TARGET - 1) <= SD_TOL and (best is None or (n, abs(f - SD_TARGET)) < best[0]):
                    best = ((n, abs(f - SD_TARGET)), m, n, c, f)
    _, m, n, c, f = best
    print(f"second PLL for the SDRAM clock (integer, smallest N, closest): M={m} N={n} C={c} "
          f"VCO={REF * m / n / 1e6:.3f} MHz SDRAM={f / 1e6:.6f} MHz ({(f / SD_TARGET - 1) * 100:+.3f}%)")


def plls(path):
    """Each altera_pll in a file: its parameters as strings."""
    text = path.read_text()
    out = []
    for block in re.findall(r"altera_pll\s*#\((.*?)\)\s*\w+\s*\(", text, re.S):
        out.append(dict(re.findall(r"\.(\w+)\(\"?([^\"\)]*)\"?\)", block)))
    return out


def mhz(s):
    return float(s.split()[0]) * 1e6


def check_native(path):
    """pll_native's power-up configuration: counters and VCO. Returns its post divider."""
    (p,) = plls(path)
    m = int(p["m_cnt_hi_div"]) + int(p["m_cnt_lo_div"])
    k = int(p["pll_fractional_division"]) if p["fractional_vco_multiplier"] == "true" else 0
    n = 1 if p["n_cnt_bypass_en"] == "true" else int(p["n_cnt_hi_div"]) + int(p["n_cnt_lo_div"])
    c = int(p["c_cnt_hi_div0"]) + int(p["c_cnt_lo_div0"])
    div = int(p["pll_vco_div"])
    ref = mhz(p["reference_clock_frequency"])
    vco = ref / n * (m + k / 2**32)
    f = vco / c
    report(ref == REF and VCO_MIN <= vco * div <= VCO_MAX and abs(f - mhz(p["output_clock_frequency0"])) < 1,
           f"pll_native power-up: ref {ref / 1e6} MHz M={m} K={k} N={n} C={c} vco_div={div} "
           f"physical VCO {vco * div / 1e6:.3f} MHz, out {f / 1e6:.6f} MHz")
    return div


def check_words(path, div):
    """The video families: shipped words against upstream's 50 MHz result, and the physical VCO."""
    words = {}
    for f, name, base, val in re.findall(r"(\d): ([mkc])_word = 32'([hd])([0-9A-Fa-f]+);", path.read_text()):
        words[(int(f), name)] = int(val, 16 if base == "h" else 10)
    for f in range(4):
        if not all((f, x) in words for x in "mkc"):
            report(False, f"family {f}: words missing in {path}")
            continue
        cnt = []
        for x in "mc":                              # [7:0] low, [15:8] high, [16] bypass, [17] odd
            w = words[(f, x)]
            lo, hi, byp, odd = w & 0xFF, (w >> 8) & 0xFF, (w >> 16) & 1, (w >> 17) & 1
            cnt.append(1 if byp else hi + lo)
            if not byp and (odd != (hi != lo) or hi - lo not in (0, 1) or w >> 18):
                report(False, f"family {f}: {x} word {w:#x} is not a valid counter word")
        m, c = cnt
        k = words[(f, "k")]
        fout = REF * (m + k / 2**32) / c
        um, uk, uc = UPSTREAM[f]
        up = 50e6 * (um + uk / 2**32) / uc
        ppm = (fout / up - 1) * 1e6
        vco = REF * (m + k / 2**32) * div
        # hardware F30: a C write does not reach the output counter, so every family keeps pll_native's C (8)
        report(c == 8, f"family {f}: C={c} (must stay 8, pll_native's power-up C)")
        report(abs(ppm) <= 1 and round(up / 1e3) == round(UPSTREAM_MHZ[f] * 1e3) and VCO_MIN <= vco <= VCO_MAX
               and fout <= FOUT_MAX,
               f"family {f}: M={m} K={k} C={c} {fout / 1e6:.6f} MHz (upstream {up / 1e6:.6f}, {ppm:+.6f} ppm), "
               f"physical VCO {vco / 1e6:.3f} MHz")


def check_core(path):
    """pll_core_0002.v: PLL 0 gives 80, 40, 40 +90 degrees, 80 + the PSRAM1 chip clock phase; PLL 1 the SDRAM clock (as declared; the counters and
    VCO are Quartus's, checked by its fitter and recorded in docs/fit-log.md)."""
    p = plls(path)
    report(len(p) == 2, f"pll_core: {len(p)} altera_pll instances (core, SDRAM)")
    for i, w in enumerate([[80e6, 40e6, 40e6, 80e6], [None]][:len(p)]):
        report(mhz(p[i]["reference_clock_frequency"]) == REF, f"pll_core PLL {i}: ref {p[i]['reference_clock_frequency']}")
        for j, target in enumerate(w):
            f = mhz(p[i][f"output_clock_frequency{j}"])
            report(f == target if target else abs(f / SD_TARGET - 1) <= SD_TOL,
                   f"pll_core PLL {i} outclk {j}: {f / 1e6:.6f} MHz")
    if p:
        report(p[0]["phase_shift2"] == "6250 ps", f"pll_core outclk 2 phase {p[0]['phase_shift2']} (90 degrees of 40 MHz)")
        ph = float(p[0]["phase_shift3"].split()[0])
        step = 1e12 / (640e6 * 8)   # 195.3125 ps: off a step, Quartus re-solves the PLL and the other outputs move
        report(p[0]["number_of_clocks"] == "4" and abs(ph - round(ph / step) * step) <= 5,
               f"pll_core outclk 3 phase {ph:.0f} ps = {ph / step:.3f} VCO steps (PSRAM1 chip clock)")


def build_files(qsf, proj=None):
    """Source files a Quartus revision compiles: its VERILOG/SYSTEMVERILOG files, following `source` (relative to
    the project directory) and QIP files (their [file join $::quartus(qip_path) ...] entries)."""
    proj = proj or qsf.parent
    out = []
    for line in qsf.read_text().splitlines():
        m = re.match(r"\s*source\s+(\S+)", line)
        if m:
            out += build_files((proj / m[1]).resolve(), proj)
            continue
        m = re.match(r"\s*set_global_assignment\s+-name\s+(\w+)\s+(\S+)", line)
        if not m:
            continue
        f = (proj / m[2]).resolve()
        if m[1] in ("VERILOG_FILE", "SYSTEMVERILOG_FILE"):
            out.append(f)
        elif m[1] == "QIP_FILE":
            for q in re.findall(r"file join \$::quartus\(qip_path\) \"?([^\"\]]+)\"?\]", f.read_text()):
                out.append((f.parent / q).resolve())
    return out


def compiled(files, name, want):
    """The one compiled file called name; it must be want (the rtl/pocket copy)."""
    hits = [f for f in files if f.name == name]
    ok = hits == [want.resolve()]
    report(ok, f"build compiles {name}: {', '.join(h.relative_to(ROOT).as_posix() for h in hits) or 'none'}")
    return hits[0] if hits else want


def main(argv):
    args = dict(zip(argv[::2], argv[1::2]))
    search()
    files = build_files(pathlib.Path(args.get("--qsf", ROOT / "synth/x68000/x68000.qsf")).resolve())
    vclk = compiled(files, "x68k_video_clock.sv", ROOT / "rtl/pocket/x68k_video_clock.sv")
    native = compiled(files, "pll_native.v", ROOT / "rtl/pocket/pll_native.v")
    core = compiled(files, "pll_core_0002.v", ROOT / "rtl/pocket/pll_core_0002.v")
    src = vclk.read_text()
    report('`include "x68k_video_words.svh"' in src and not re.search(r"function\s+automatic\s+\[31:0\]\s+[mkc]_word", src),
           f"{vclk.name} takes its words from x68k_video_words.svh only")
    div = check_native(native)
    words = pathlib.Path(args["--words"]) if "--words" in args else vclk.parent / "x68k_video_words.svh"
    if words.is_file():
        check_words(words, div)
    else:
        report(False, f"no words file {words.as_posix()}")
    check_core(core)
    print("PLL CHECK PASSED" if not fails else f"PLL CHECK FAILED ({fails})")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
