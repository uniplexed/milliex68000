#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Run X68000 games in MAME (the oracle) and log what they do to the video hardware.

    python -I tools/mame/census.py <title dir or zip> [...] [--frames N] [--jobs J] [--out DIR] [--snap F1,F2]

MAME is the machine of this repo's boot.rom: IPL 1.0, CGROM, the same ROM bytes. Each run gets fresh cfg and nvram
and a COPY of the disks (a game writes to them). The first two disks (sorted, alternates ignored) go in drives 0
and 1. Per game it writes <out>/<name>/census.log and a summary line in <out>/summary.tsv.
Environment: MAME_BIN (default: mame on the PATH), BOOT_ROM (default build/x68000_mister/releases/boot.rom).
"""
import argparse, collections, concurrent.futures as cf, os, pathlib, re, shutil, subprocess, sys, tempfile, zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(ROOT / "tools"))
from make_instances import has_human
MAME = os.environ.get("MAME_BIN", "mame")
PLAY = False        # --play: boot disk first, automatic disk change and button presses (census.lua)
BOOT = pathlib.Path(os.environ.get("BOOT_ROM", ROOT / "build/x68000_mister/releases/boot.rom"))
EXTS = {".hdm", ".xdf", ".dim", ".d88", ".2hd", ".fdi"}

def disks_of(src, work):
    """Extract the title's [FD] zips (or a zip, or a folder of images) into work; return the sorted image paths."""
    src = pathlib.Path(src)
    zips = [src] if src.suffix == ".zip" else sorted(p for p in src.glob("*.zip") if "[FD]" in p.name and "[Set" not in p.name) if src.is_dir() else []
    out = []
    for z in zips:
        with zipfile.ZipFile(z) as zf:
            for i in zf.infolist():
                n = i.filename
                if i.is_dir() or n.startswith("alts/") or "/alts/" in n or pathlib.Path(n).suffix.lower() not in EXTS: continue
                dst = work / "disks" / pathlib.Path(n).name
                dst.parent.mkdir(exist_ok=True)
                dst.write_bytes(zf.read(i)); out.append(dst)
    if src.is_dir() and not zips:
        for p in sorted(src.iterdir()):
            if p.suffix.lower() in EXTS: shutil.copy(p, work / p.name); out.append(work / p.name)
    return sorted(out, key=lambda p: p.name)

def run(src, frames, outdir, snap):
    try:
        return run1(src, frames, outdir, snap)
    except Exception as e:      # a bad zip or the like: this title only
        return pathlib.Path(src).name, f"error {type(e).__name__}: {e}"

def run1(src, frames, outdir, snap):
    name = re.sub(r"[^A-Za-z0-9._-]+", "_", pathlib.Path(src).stem if str(src).endswith(".zip") else pathlib.Path(src).name)
    od = pathlib.Path(outdir) / name; od.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="mame_") as w:
        w = pathlib.Path(w)
        (w / "roms/x68000").mkdir(parents=True)
        b = BOOT.read_bytes()
        (w / "roms/x68000/cgrom.dat").write_bytes(b[:0xC0000]); (w / "roms/x68000/iplrom.dat").write_bytes(b[0xE0000:0x100000])
        imgs = disks_of(src, w)
        if not imgs: return name, "no disk images"
        if PLAY:        # the game list's order: a boot disk first when the first one does not boot
            boot = [p for p in imgs if has_human(str(p))]
            if boot and boot[0] != imgs[0]:
                system = [p for p in boot if "system" in p.name.lower()]
                pick = system[0] if len(system) == 1 else boot[0]
                imgs = [pick] + [p for p in imgs if p != pick]
        args = [MAME, "-noreadconfig", "-rompath", str(w / "roms"), "x68000", "-bios", "ipl10", "-video", "none", "-sound", "none",
                "-nothrottle", "-seconds_to_run", str(int(frames / 55) + 1), "-skip_gameinfo", "-autoboot_delay", "0", "-cfg_directory", str(w / "cfg"), "-nvram_directory", str(w / "nvram"),
                "-snapshot_directory", str(od), "-flop1", str(imgs[0])]
        if len(imgs) > 1: args += ["-flop2", str(imgs[1])]
        env = dict(os.environ, CENSUS_OUT=str(od / "census.log"), SNAP_DIR=str(od), SNAP_AT=snap)
        if PLAY: env.update(CENSUS_DISKS=";".join(str(p) for p in imgs[:7]), CENSUS_PRESS="1")
        args += ["-autoboot_script", str(ROOT / "tools/mame/census.lua")]
        try:
            r = subprocess.run(args, env=env, capture_output=True, text=True, timeout=max(300, frames // 2))
            (od / "mame.out").write_text(r.stdout + r.stderr, encoding="utf-8", errors="replace")
        except subprocess.TimeoutExpired:
            return name, "timeout"
    return name, summarize(od / "census.log", len(imgs))

def summarize(log, n):
    if not log.exists(): return "no log"
    geo, rc, fc, nfdc, last, nscroll, regs, pad, nchg = [], 0, 0, 0, 0, 0, {}, {1: 0, 2: 0}, 0
    for l in log.read_text().splitlines():
        t = l.split()
        if t[0] == "M": geo.append(f"{t[2]}x{t[3]}@{t[4]}")
        elif t[0] == "O": rc += bool(int(t[2], 16) & 0x8); fc += bool(int(t[2], 16) & 0x2)
        elif t[0] == "F": nfdc += 1
        elif t[0] == "R": regs[int(t[2])] = t[3]
        elif t[0] == "J": pad[int(t[2])] = int(t[3])
        elif t[0] == "D": nchg += 1
        last = int(t[1])
        if t[0] == "S": nscroll = int(t[2])
    return f"disks={n} geo={','.join(dict.fromkeys(geo))} raster_copy={rc} fast_clear={fc}  scroll_changes={nscroll} crtc={' '.join(f'R{k}={regs[k]}' for k in sorted(regs) if k < 10 or k == 20)} strobes_per_frame={pad[1]}/{pad[2]} disk_changes={nchg} last_frame={last}"

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("src", nargs="*"); ap.add_argument("--all", help="every title folder in this collection folder (the command line is too short for 600 paths)"); ap.add_argument("--frames", type=int, default=3000)
    ap.add_argument("--jobs", type=int, default=4); ap.add_argument("--out", default=str(ROOT / "build/mame/census"))
    ap.add_argument("--snap", default="")
    ap.add_argument("--play", action="store_true", help="boot disk first, change disks, press buttons (census.lua)")
    a = ap.parse_args()
    PLAY = a.play
    if a.all: a.src += sorted(str(p) for p in pathlib.Path(a.all).iterdir() if p.is_dir())
    sm_path = pathlib.Path(a.out) / "summary.tsv"      # a rerun skips the titles already in it
    done = {l.split("	")[0] for l in sm_path.read_text(encoding="utf-8").splitlines()} if sm_path.exists() else set()
    a.src = [s for s in a.src if re.sub(r"[^A-Za-z0-9._-]+", "_", pathlib.Path(s).stem if str(s).endswith(".zip") else pathlib.Path(s).name) not in done]
    pathlib.Path(a.out).mkdir(parents=True, exist_ok=True)
    with cf.ThreadPoolExecutor(a.jobs) as ex, open(pathlib.Path(a.out) / "summary.tsv", "a", encoding="utf-8") as sm:
        for name, s in ex.map(lambda s: run(s, a.frames, a.out, a.snap), a.src):
            print(f"{name}\t{s}", flush=True); sm.write(f"{name}\t{s}\n"); sm.flush()
