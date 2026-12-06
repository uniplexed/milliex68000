# SPDX-License-Identifier: GPL-3.0-or-later
"""Check tools/check_upstream.py: the path classes, the rewrite table and a past range of the real submodule."""
import pathlib

import check_upstream as cu

used = cu.compiled()
assert len(used) > 80, len(used)

for path, kind in {
    "rtl/sound/jt51/jt51_pg.v": "patched",
    "rtl/sound/jt51/jt51_exprom.v": "patched",
    "rtl/sound/jt51/jt51_noise.v": "as-is",          # copied to build/jt51 unchanged
    "rtl/sound/jt51/filter/jt51_fir.v": "unused",
    "rtl/DMAC/dma1ch.vhd": "rewritten",
    "rtl/FDC/FDCs.vhd": "rewritten",
    "rtl/FDC_xdf/new_file.vhd": "rewritten",
    "rtl/diskemu_xdf/fdc_mister.vhd": "rewritten",
    "rtl/memory/memcont.vhd": "rewritten",
    "rtl/ddram.sv": "rewritten",
    "rtl/X68K_top.vhd": "rewritten",
    "rtl/VIDEO/vidcont.vhd": "rewritten",
    "X68000.sv": "rewritten",
    "files.qip": "rewritten",
    "sys/hps_io.sv": "rewritten",
    "rtl/FX68K/fx68k.sv": "as-is",
    "rtl/FX68K/microrom.mem": "as-is",
    "rtl/memory/nvram.vhd": "as-is",                 # compiled files win over the directory they sit in
    "sys/pll_cfg/altera_pll_reconfig_core.v": "as-is",
    "rtl/sound/IKAOPM/IKAOPM.v": "unused",
    "releases/X68000_20261102.rbf": "unused",
    "rtl/something_new.vhd": "unknown",
}.items():
    assert cu.classify(path, used)[0] == kind, (path, cu.classify(path, used))

for prefix, ours in cu.REWRITTEN.items():
    for local in ours:
        assert (cu.ROOT / local).exists(), local
    up = cu.UP / prefix
    assert up.exists() or prefix.rstrip("/") == "rtl/FDC_xdf", f"{prefix} is not in the upstream tree"

# a real past range: the last commits of the pinned version
base, commits = cu.check(base="bb4368b~1", tip="4ed1454", fetch=False)
subjects = " | ".join(c["subject"] for c in commits)
assert len(commits) == 3 and "#75" in subjects, (len(commits), subjects)
kinds = {kind for c in commits for _, kind, _ in c["files"]}
assert {"rewritten", "as-is", "patched"} <= kinds, kinds
assert cu.main(["--base", "4ed1454", "--tip", "4ed1454", "--no-fetch"]) == 0
assert cu.main(["--base", "0000000", "--no-fetch"]) == 2
print("test_check_upstream: OK")
