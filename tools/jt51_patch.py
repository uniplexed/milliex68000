# SPDX-License-Identifier: GPL-3.0-or-later
"""Write the patched jt51 to build/jt51 from upstream/X68000_MiSTer/rtl/sound/jt51, applying rtl/jt51/patches in order."""
import pathlib
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "upstream" / "X68000_MiSTer" / "rtl" / "sound" / "jt51"
OUT = ROOT / "build" / "jt51"
PATCHES = ROOT / "rtl" / "jt51" / "patches"
GIT_PATCH = pathlib.Path(r"C:\Program Files\Git\usr\bin\patch.exe")

# The ten patches of the 774-ALM, 2-DSP variant (synth/jt51_measure vfin); p07 made things worse and is left out.
# Order matters: p01, p03, p04 and p10 all edit jt51_pg.v, p06 and p09 both edit jt51_eg.v.
NAMES = [
    "p01_phinc_rom_bram", "p02_op_rom_fold", "p03_pg_merge_adders", "p04_pg_mul_half", "p05_pm_share_addsub",
    "p06_eg_merge_adders", "p08_reg_update_dist", "p09_eg_share_attack_decay", "p10_pg_octave_dsp",
    "p11_acc_share_lim",
]


def main():
    patch = shutil.which("patch") or (str(GIT_PATCH) if GIT_PATCH.is_file() else None)
    if not patch:
        sys.exit("jt51_patch: no patch executable found")
    if OUT.exists():
        shutil.rmtree(OUT)
    OUT.parent.mkdir(exist_ok=True)
    shutil.copytree(SRC, OUT, ignore=shutil.ignore_patterns("*.qip", "deprecated", "filter"))
    for name in NAMES:
        r = subprocess.run([patch, "-p1", "-s", "--binary", "-i", str(PATCHES / f"{name}.patch")], cwd=OUT)
        if r.returncode:
            sys.exit(f"jt51_patch: {name} failed to apply")
    for f in OUT.glob("*.orig"):
        f.unlink()
    print(f"jt51_patch: {len(NAMES)} patches applied to {OUT}")


if __name__ == "__main__":
    main()
