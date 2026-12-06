# SPDX-License-Identifier: GPL-3.0-or-later
"""Check that every rewritten block survived into the integrated fit.

usage: python tools/fit_floor.py <fit.rpt>     exit 1 naming each entity missing or under its floor
       python tools/fit_floor.py --selftest

A block that synthesis trimmed away (a tied-off port, a dead clock) shows as a tiny entity, so the fit's total
would look good for the wrong reason. Floor: 60% of the block's measured standalone ALMs. Size is the largest
instance's "ALMs needed" in the fit's resource-by-entity table (parsed by tools/map_entities.py).
"""
import sys

from map_entities import entity_rows, size

STANDALONE = {
    # Report section 2.4 prototypes: the floors as given in the M1 plan (Task 11), 60% of the measured size.
    "DMA63450": 1230 / 0.6,
    "x68_pocket_mem": 920 / 0.6,
    "jt51": 460 / 0.6,
    "fx68k": 1150 / 0.6,
    "vidcont": 830 / 0.6,
    "fdu": 2075.5,        # synth/disk_proto/p_fdu/out_fdu/fdu.fit.rpt, |fdu:u|
    # synth/disk_proto/p_res_strip/out_res/res.fit.rpt, |diskemu:u|: rtl/disk/diskemu.vhd, the D88 path stripped
    # (Task 11 Step 4.1). Upstream's residual diskemu measured 2163.9 in synth/disk_proto/p_res.
    "diskemu": 1168.0,
    "x68_media": 395.5,   # synth/pocket_layer/out_layer/pocket_layer.fit.rpt, |x68_media:media|
    "x68_input": 513.3,   # synth/pocket_layer/out_layer/pocket_layer.fit.rpt, |x68_input:input_i|
}
FLOOR = 0.6


def check(lines):
    """Return a list of failure strings, one per entity missing or under its floor."""
    best = {}
    for _, cols in entity_rows(lines, fit=True):
        ent = cols[1].lstrip("|").split(":")[0]
        if ent in STANDALONE:
            best[ent] = max(best.get(ent, 0.0), size(cols))
    fails = []
    for ent, alone in STANDALONE.items():
        floor = FLOOR * alone
        if ent not in best:
            fails.append(f"{ent}: missing from the fit's entity table")
        elif best[ent] < floor:
            fails.append(f"{ent}: {best[ent]:.1f} ALMs, under its floor {floor:.0f}")
    return fails, best


def fake_report(sizes):
    rows = [f";    |{e}:i{n}| ; {a:.1f} (0.0) ;" for n, (e, a) in enumerate(sizes.items())]
    return ["; Fitter Resource Utilization by Entity", "+--", "; Compilation Hierarchy Node ; ALMs needed ;", "+--",
            "; |apf_top ; 99999.0 (0.0) ;", *rows, "+--"]


def selftest():
    full = dict(STANDALONE)
    fails, _ = check(fake_report(full))
    assert fails == [], fails
    fails, _ = check(fake_report({**full, "jt51": 300}))
    assert len(fails) == 1 and fails[0].startswith("jt51:"), fails
    fails, _ = check(fake_report({e: a for e, a in full.items() if e != "fdu"}))
    assert len(fails) == 1 and fails[0].startswith("fdu:") and "missing" in fails[0], fails
    print("fit_floor selftest PASS")
    return 0


def main(argv):
    if argv == ["--selftest"]:
        return selftest()
    if len(argv) != 1:
        sys.exit(__doc__)
    try:
        fails, best = check(open(argv[0], encoding="utf-8", errors="replace").read().splitlines())
    except ValueError as e:  # a fit that stopped before placement has no entity table
        print(f"fit_floor FAIL: {e}")
        return 1
    for ent, alone in STANDALONE.items():
        print(f"{ent:16} {best.get(ent, 0):8.1f} ALMs  floor {FLOOR * alone:6.0f}  standalone {alone:6.0f}")
    for f in fails:
        print("FAIL", f)
    print("fit_floor", "FAIL" if fails else "PASS")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
