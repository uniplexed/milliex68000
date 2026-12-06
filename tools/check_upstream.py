# SPDX-License-Identifier: GPL-3.0-or-later
"""List what MiSTer X68000 has committed since the version this core pins: python tools/check_upstream.py

Informs only. Its one write is `git fetch` in the submodule: nothing is checked out, merged or updated.
Each changed upstream file is marked:
  !! patched    this core applies patches to it: they must still apply
  !! rewritten  this core has its own version: the change must be ported by hand, if it applies
  ?? unknown    in neither the build nor the tables below (a new file, a file list): look at it
     as-is      compiled unchanged: updating the submodule brings the change
Files this core does not use are only counted.
--base SHA and --tip REF compare another range, --no-fetch works offline. Exit 0: checked; 2: could not check.
"""
import argparse
import os
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SUB = "upstream/X68000_MiSTer"
UP = ROOT / SUB
PATCHED = "rtl/sound/jt51/"
DISK = ["rtl/disk", "rtl/fdd"]
# upstream path prefix (a file or a directory) -> this core's replacement. Compiled upstream files win over this table.
REWRITTEN = {
    "rtl/DMAC/": ["rtl/dma"],
    "rtl/FDC/": DISK,
    "rtl/FDC_xdf/": DISK,
    "rtl/diskemu/": DISK,
    "rtl/diskemu_xdf/": DISK,
    "rtl/memory/": ["rtl/mem"],
    "rtl/ddram.sv": ["rtl/mem"],
    "rtl/X68K_top.vhd": ["rtl/top/X68K_top.vhd"],
    "rtl/rtc/rp5c15.vhd": ["rtl/rtc/rp5c15.vhd"],
    "rtl/SPRITE/spritec.vhd": ["rtl/video/spritec.vhd"],
    "rtl/rastercopy.vhd": ["rtl/video/rastercopy.vhd"],
    "rtl/VIDEO/vc_compositor.vhd": ["rtl/video/vc_compositor.vhd"],
    "rtl/VIDEO/vidcont.vhd": ["rtl/video/vidcont.vhd"],
    "rtl/VIDEO/pll_native.v": ["rtl/pocket/pll_native.v"],
    "rtl/VIDEO/x68k_video_clock.sv": ["rtl/pocket/x68k_video_clock.sv"],
    "rtl/pll": ["rtl/pocket/pll_core.v"],
    "X68000.sv": ["rtl/top/x68000_pocket.sv", "rtl/pocket"],
    "files.qip": ["synth/x68000_core.qsf"],
    "sys/hps_io.sv": ["rtl/pocket/x68_input.sv"],
}
# MiSTer framework, project files and parts this core leaves out
UNUSED = ("sys/", "releases/", PATCHED + "filter/", PATCHED + "deprecated/", "rtl/sound/IKAOPM/", "rtl/sound/midiif/", "rtl/USART/", "X68000.q", "X68000.sdc",
          "README", "readme", "LICENSE", ".git", "clean.bat", "jtag.cdf")
PROJECTS = ["synth/x68000_core.qsf", "synth/pocket_common.qsf", "synth/x68000/x68000.qsf"]
# upstream files the benches read that no Quartus project lists
SIM_ONLY = ["sys/pll_cfg/altera_pll_reconfig_top.v", "sys/pll_cfg/altera_pll_reconfig_core.v"]


class CheckError(Exception):
    pass


def compiled():
    """Upstream files the Quartus projects list (following .qip files) or the benches read, lower case."""
    seen = set()

    def scan(project, base):
        for line in project.read_text(errors="replace").splitlines():
            m = None if line.lstrip().startswith("#") else re.search(r"-name\s+\w*(?:FILE|SEARCH_PATH)\s+(.*)", line)
            if not m:
                continue
            rest = m.group(1)
            j = re.search(r'qip_path\)\s+"?([^"\]]+)"?', rest)
            path = project.parent / j.group(1).strip() if j else base / rest.split()[0].strip('"')
            path = path.resolve()
            if path not in seen:
                seen.add(path)
                if path.suffix == ".qip" and path.exists():
                    scan(path, path.parent)

    for name in PROJECTS:
        scan(ROOT / name, ROOT / "synth/x68000")
    files = {p.relative_to(UP).as_posix().lower() for p in seen if UP in p.parents}
    # the projects compile the jt51 copy that tools/jt51_patch.py writes to build/jt51
    files |= {(PATCHED + p.name).lower() for p in seen if p.parent == ROOT / "build" / "jt51"}
    if not files:
        raise CheckError(f"no upstream source found: is the submodule {SUB} checked out?")
    # memory images are named inside the sources, not in the projects
    text = "".join(p.read_text(errors="replace").lower() for p in seen if p.is_file() and p.suffix != ".mif")
    for p in UP.rglob("*"):
        if p.suffix.lower() in (".mif", ".mem", ".hex") and p.name.lower() in text:
            files.add(p.relative_to(UP).as_posix().lower())
    return files | {s.lower() for s in SIM_ONLY}


def patched_names():
    """The jt51 files the patches edit."""
    return {m for p in (ROOT / "rtl/jt51/patches").glob("*.patch")
            for m in re.findall(r"^\+\+\+ [^/\s]+/(\S+)", p.read_text(errors="replace"), re.M)}


def classify(path, used):
    """(kind, this core's files) for an upstream path."""
    if path.startswith(PATCHED) and path[len(PATCHED):] in patched_names():
        return "patched", ["rtl/jt51/patches"]
    if path.lower() in used:
        return "as-is", []
    for prefix, ours in REWRITTEN.items():
        if path.startswith(prefix):
            return "rewritten", ours
    if path.startswith(UNUSED):
        return "unused", []
    return "unknown", []


def git(*args, cwd=UP, timeout=30):
    env = dict(os.environ, GIT_TERMINAL_PROMPT="0")
    try:
        r = subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, text=True, encoding="utf-8",
                           errors="replace", env=env, timeout=timeout)
    except (OSError, subprocess.TimeoutExpired) as e:
        raise CheckError(f"git {args[0]}: {e}") from e
    if r.returncode:
        raise CheckError(f"git {args[0]}: {r.stderr.strip()}")
    return r.stdout


def check(base=None, tip="origin/master", fetch=True):
    """(base, commits in base..tip), newest first; base defaults to the commit the superproject pins."""
    if not (UP / ".git").exists():                  # git -C would silently answer for the superproject
        raise CheckError(f"the submodule {SUB} is not checked out")
    if base is None:
        base = git("ls-tree", "HEAD", SUB, cwd=ROOT).split()[2]
    if fetch:
        git("fetch", "-q", "origin", "master")
    used = compiled()
    out = git("log", "--format=%x01%h%x09%ad%x09%s", "--date=short", "--name-only", "--no-renames",
              "--diff-merges=first-parent", f"{base}..{tip}", "--")
    commits = []
    for block in out.split("\x01")[1:]:
        head, *paths = block.strip("\n").split("\n")
        sha, date, subject = head.split("\t", 2)
        commits.append({"sha": sha, "date": date, "subject": subject,
                        "files": [(p, *classify(p, used)) for p in paths if p]})
    return base, commits


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--base", help="compare from this commit instead of the pinned one")
    ap.add_argument("--tip", default="origin/master")
    ap.add_argument("--no-fetch", action="store_true")
    a = ap.parse_args(argv)
    try:
        base, commits = check(a.base, a.tip, not a.no_fetch)
    except CheckError as e:
        print(f"upstream check: COULD NOT CHECK ({e})")
        return 2
    if not commits:
        print(f"upstream check: no commits after {base[:7]} in {a.tip}")
        return 0
    marks = {"patched": "!!", "rewritten": "!!", "unknown": "??", "as-is": "  "}
    attention = 0
    for c in commits:
        print(f"{c['sha']} {c['date']} {c['subject']}")
        for path, kind, ours in c["files"]:
            if kind != "unused":
                print(f"  {marks[kind]} {kind:9} {path}" + (f"  -> {', '.join(ours)}" if ours else ""))
        skipped = sum(kind == "unused" for _, kind, _ in c["files"])
        if skipped:
            print(f"     ({skipped} unused files)")
        attention += any(marks.get(kind, "  ").strip() for _, kind, _ in c["files"])
    print(f"upstream check: WARNING, {len(commits)} commits after {base[:7]} in {a.tip}, "
          f"{attention} touching patched, rewritten or unknown files")
    return 0


if __name__ == "__main__":
    sys.exit(main())
