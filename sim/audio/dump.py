"""Record a title's audio from MAME at the YM2151's native rate (4 MHz / 64 = 62500 Hz).

Usage: python -I dump.py <title dir> <out.wav> [seconds]
Environment: MAME_BIN, BOOT_ROM (as tools/mame/census.py). MAME 0.289 writes 6 channels; channel 0 is used.
"""
import os, pathlib, shutil, subprocess, sys, tempfile, zipfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
MAME = os.environ.get("MAME_BIN", "mame")
BOOT = pathlib.Path(os.environ.get("BOOT_ROM", ROOT / "build/x68000_mister/releases/boot.rom"))
EXTS = {".hdm", ".xdf", ".dim", ".d88", ".2hd", ".fdi"}

src, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]).resolve()
secs = sys.argv[3] if len(sys.argv) > 3 else "70"
with tempfile.TemporaryDirectory(prefix="mame_aud_") as w:
    w = pathlib.Path(w)
    (w / "roms/x68000").mkdir(parents=True)
    b = BOOT.read_bytes()
    (w / "roms/x68000/cgrom.dat").write_bytes(b[:0xC0000])
    (w / "roms/x68000/iplrom.dat").write_bytes(b[0xE0000:0x100000])
    imgs = []
    for z in sorted(p for p in src.glob("*.zip") if "[FD]" in p.name and "[Set" not in p.name):
        with zipfile.ZipFile(z) as zf:
            for i in zf.infolist():
                n = i.filename
                if i.is_dir() or "alts/" in n or pathlib.Path(n).suffix.lower() not in EXTS:
                    continue
                d = w / pathlib.Path(n).name
                d.write_bytes(zf.read(i)); imgs.append(d)
    imgs.sort(key=lambda p: p.name)
    args = [MAME, "-noreadconfig", "-rompath", str(w / "roms"), "x68000", "-bios", "ipl10", "-video", "none",
            "-sound", "none", "-samplerate", "62500", "-wavwrite", str(out), "-nothrottle", "-seconds_to_run", secs,
            "-skip_gameinfo", "-cfg_directory", str(w / "cfg"), "-nvram_directory", str(w / "nvram"), "-snapshot_directory", str(w / "snap"),
            "-flop1", str(imgs[0])]
    if len(imgs) > 1:
        args += ["-flop2", str(imgs[1])]
    r = subprocess.run(args, capture_output=True, text=True, timeout=1800)
    print(r.returncode, r.stdout[-300:], r.stderr[-300:])
