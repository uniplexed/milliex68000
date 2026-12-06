# SPDX-License-Identifier: GPL-3.0-or-later
"""Build and run tb_pocketmem with Verilator; PASS (exit 0) only on 0 data errors, 0 missed video deadlines and
PSRAM1 burst reads made.

usage: python sim/mem/run.py <config>
  config = n<lines> (10 MHz CPU) or t<lines> (turbo, 20 MHz CPU); lines = 31.75 us scanlines, e.g. n260, t260, n40;
           a trailing f takes PSRAM1's pin delays at the fast corner (default slow), e.g. n260f; a trailing s starts
           PSRAM1 synchronous with another core's BCR, as the chips keep it across cores, e.g. n40s, n40fs.
env: OSS_CAD (default ../neomillie/tools/oss-cad-suite), NEO_PERL (default ../neomillie/tools/perl),
     SD_CLK_NS (SDRAM clock period in ns, default the bench's 10.34),
     MEM_RTL (a directory with the rtl/mem files to use instead, for mutants; the build dir gets its name),
     C1_PHASE_NS (PSRAM1's chip clock phase in ns instead of pll_core's, for the mutation check; ditto).
Explicit X (the PSRAM1 model's invalid read data) is a random value (--x-assign unique), so a word taken outside
its window does not read as a plausible 0.
"""
import os, pathlib, re, shutil, subprocess, sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
SUITE = pathlib.Path(os.environ.get("OSS_CAD", ROOT.parent / "neomillie" / "tools" / "oss-cad-suite"))
PERL_LIB = pathlib.Path(os.environ.get("NEO_PERL", ROOT.parent / "neomillie" / "tools" / "perl"))
GIT_USR_BIN = pathlib.Path(r"C:\Program Files\Git\usr\bin")
SIM = ["sim/mem/" + f for f in ("tb_pocketmem.sv", "altera_stubs.sv", "psram_model.sv", "sdram_model.sv",
                                "cellularram_burst_model.sv", "cachememwn_model.sv")]
RTL_DIR = pathlib.Path(os.environ.get("MEM_RTL", ROOT / "rtl" / "mem")).resolve()
RTL = [pathlib.Path(os.path.relpath(RTL_DIR / f, ROOT)).as_posix()
       for f in ("cram_ctrl.sv", "cram_burst.sv", "sdram_fp.sv", "gv_sdram.sv", "tv_burst.sv",
                                "x68_pocket_mem.sv")]


def posix(p):
    p = pathlib.Path(p)
    return f"/{p.drive[0].lower()}{p.as_posix()[2:]}" if p.drive else p.as_posix()


def fail(msg):
    print(msg)
    print("FAIL")
    sys.exit(1)


def main():
    m = re.fullmatch(r"([nt])(\d+)(f?)(s?)", sys.argv[1]) if len(sys.argv) == 2 else None
    if not m:
        sys.exit(__doc__)
    tag = sys.argv[1]
    defines = [f"+define+LINES={m[2]}"] + (["+define+TURBO"] if m[1] == "t" else []) + \
              (["+define+CRAM1_FAST"] if m[3] else []) + (["+define+CRAM1_PRESYNC"] if m[4] else [])
    if "MEM_RTL" in os.environ:
        tag += "_" + RTL_DIR.name
    if "C1_PHASE_NS" in os.environ:
        defines.append(f"+define+CRAM1_PHASE={os.environ['C1_PHASE_NS']}")
        tag += "_ph" + os.environ["C1_PHASE_NS"]
    if "SD_CLK_NS" in os.environ:
        defines.append(f"+define+SD_CLK_NS={os.environ['SD_CLK_NS']}")
    env = dict(os.environ)
    env["PATH"] = os.pathsep.join([str(SUITE / "bin"), str(SUITE / "lib"), env.get("PATH", "")])
    if not shutil.which("perl", path=env["PATH"]) or not shutil.which("make", path=env["PATH"]):
        env["PATH"] += os.pathsep + str(GIT_USR_BIN)   # perl and make from Git for Windows
    if not shutil.which("make", path=env["PATH"]):
        env["MAKE"] = "mingw32-make"
    env["PERL5LIB"] = posix(PERL_LIB)
    perl = shutil.which("perl", path=env["PATH"]) or str(GIT_USR_BIN / "perl.exe")
    mdir = ROOT / "build" / "sim_mem" / tag
    shutil.rmtree(mdir, ignore_errors=True)
    mdir.mkdir(parents=True)
    cmd = [perl, posix(SUITE / "bin" / "verilator"),
           "--binary", "--timing", "-Wno-fatal", "-j", "0", "--x-assign", "unique",
           "-MAKEFLAGS", "OPT_GLOBAL=-O1 OPT_FAST=-O1 OPT_SLOW=-O1",
           *defines, "--top-module", "tb_pocketmem", "--Mdir", mdir.relative_to(ROOT).as_posix(), *SIM, *RTL]
    r = subprocess.run(cmd, cwd=ROOT, env=env, capture_output=True, text=True, errors="replace")
    out = r.stdout + r.stderr
    (mdir / "build.log").write_text(out)
    bad = [l for l in out.splitlines() if l.startswith(("%Error", "%Fatal"))]
    exe = mdir / "Vtb_pocketmem.exe"
    if r.returncode or bad or not exe.exists():
        fail("\n".join(bad[:40]) or out[-4000:] + "\nbuild failed")
    r = subprocess.run([str(exe)], cwd=ROOT, env=env, capture_output=True, text=True,
                       errors="replace")
    out = r.stdout + r.stderr
    (mdir / "run.log").write_text(out)
    print(out[-6000:])
    chk = re.search(r"checks \d+, errors (\d+)", out)
    dl = re.search(r"GV fills missed (\d+), TV fills missed (\d+), clears late (\d+)", out)
    mod = re.search(r"model errors: sdram (\d+), psram0 (\d+)", out)
    p1 = re.search(r"burst reads (\d+), writes (\d+)", out)
    if not (chk and dl and mod and p1):
        fail("no summary from the bench")
    if not (int(p1[1]) and int(p1[2])):
        fail("no PSRAM1 burst reads or writes")
    if r.returncode or any(int(x) for x in chk.groups() + dl.groups() + mod.groups()):
        fail("errors or missed deadlines")
    print("PASS")


main()
