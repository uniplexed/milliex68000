# SPDX-License-Identifier: GPL-3.0-or-later
"""Bit-exact check of rtl/pocket/audio_resample.sv (Icarus), and mutants that must fail.

usage: python sim/audio/test_resample.py [--seeds N] [--count SAMPLES] [--mutants]
env OSS_CAD: the oss-cad-suite folder (default ../neomillie/tools/oss-cad-suite, as sim/mem/run.py)."""
import argparse
import concurrent.futures as cf
import math
import os
import pathlib
import random
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
from gen_resample import ONE, TAPS, table  # noqa: E402

SUITE = pathlib.Path(os.environ.get("OSS_CAD", ROOT.parent / "neomillie" / "tools" / "oss-cad-suite"))
RTL = ROOT / "rtl/pocket/audio_resample.sv"
MUTANTS = {
    "tap order": ("c_q <= coef[{phase, tap}];", "c_q <= coef[{phase, 5'd31 - tap}];"),
    "latency off by one": ("base  <= nk - 6'd33;", "base  <= nk - 6'd32;"),
    "no predictor": ("wire       near = (dk", "wire       near = 1'b0 && (dk"),
    "nudge at one step": ("up = d >= 9'sd2, down = d <= -9'sd2;", "up = d >= 9'sd1, down = d <= -9'sd1;"),
    "phase step 2": ("frac <= frac + 5'd3;", "frac <= frac + 5'd2;"),
    "no saturation": ("wire        [15:0] sat  = over ?", "wire        [15:0] sat  = 1'b0 ?"),
    "channels swapped": ("x = ch1 ? x_q[15:0] : x_q[31:16];", "x = ch1 ? x_q[31:16] : x_q[15:0];"),
    "no rounding": ("first2 ? 36'sd65536 : sum", "first2 ? 36'sd0 : sum"),
}


def s16(v):
    return v - 65536 if v & 0x8000 else v


def position(last, n, t):
    """The position to filter at, in 1/96 of a sample: predicted from the last one, steered by the measured one."""
    measured, predicted = 96 * n + 3 * t // 20, last + 125
    d = measured - predicted
    if abs(d) > 8:
        return measured
    return predicted + (1 if d >= 2 else -1 if d <= -2 else 0)


def model(coef, samples, pos, ch):
    """The output at position pos."""
    row, first = coef[pos % 96], pos // 96 - TAPS - 1
    acc = sum(row[i] * (samples[first + i][ch] if first + i >= 0 else 0) for i in range(TAPS))
    return max(-32768, min(32767, (acc + ONE // 2) >> 17))


def stimulus(seed, count):
    """Noise, full-scale squares (the filter overshoots them: saturation), tones, silence and impulses."""
    rng = random.Random(seed)
    out = []
    while len(out) < count:
        kind, length = rng.choice(("noise", "square", "square", "tone", "silence", "impulse")), rng.randint(50, 600)
        period = [rng.randint(2, 40), rng.randint(2, 40)]
        for k in range(length):
            if kind == "noise":
                v = [rng.randint(-32768, 32767) for _ in range(2)]
            elif kind == "square":
                v = [32767 if (k // p) & 1 else -32768 for p in period]
            elif kind == "tone":
                v = [int(32767 * math.sin(2 * math.pi * k / (p + 1.37))) for p in period]
            elif kind == "silence":
                v = [0, 0]
            else:
                v = [32767 if k % p == 0 else 0 for p in period]
            out.append(v)
    return out


def build(work, rtl_text):
    work.mkdir(parents=True, exist_ok=True)
    (work / "dut.sv").write_text(rtl_text)
    (work / "audio_resample.hex").write_bytes((ROOT / "rtl/pocket/audio_resample.hex").read_bytes())
    subprocess.run([str(SUITE / "bin/iverilog.exe"), "-g2012", "-o", "tb.vvp", "dut.sv",
                    str(ROOT / "rtl/pocket/audio_i2s.sv"), str(ROOT / "sim/audio/tb_resample.v")],
                   cwd=work, env=env(), check=True)


def env():
    e = dict(os.environ)
    e["PATH"] = os.pathsep.join([str(SUITE / "bin"), str(SUITE / "lib"), e.get("PATH", "")])
    return e


def run(work, seed, count):
    """Returns (outputs compared, transmitted samples compared, mismatches, saturated outputs, outputs where the
    predicted position overrode the measured one)."""
    coef, samples = table(), stimulus(seed, count + 4)
    d = work / ("seed%d" % seed)
    d.mkdir(exist_ok=True)
    (d / "stim.hex").write_text("".join("%04x%04x\n" % (a & 0xFFFF, b & 0xFFFF) for a, b in samples))
    (d / "audio_resample.hex").write_bytes((work / "audio_resample.hex").read_bytes())
    r = subprocess.run([str(SUITE / "bin/vvp.exe"), str(work / "tb.vvp"), "+count=%d" % count,
                        "+skew=%d" % (17 + 131 * seed)], cwd=d, env=env(), capture_output=True, text=True, check=True)
    outputs = sent = bad = clipped = steered = 0
    history = [(0, 0)]
    pos = 0
    for line in r.stdout.splitlines():
        f = line.split()
        if f[:1] == ["R"]:
            n, t = int(f[1]), int(f[2])
            pos = position(pos, n, t)
            steered += pos != 96 * n + 3 * t // 20
            want = tuple(model(coef, samples, pos, ch) for ch in (0, 1))
            got = (s16(int(f[3], 16)), s16(int(f[4], 16))) if "x" not in f[3] + f[4] else None
            outputs += 1
            bad += got != want
            clipped += any(v in (-32768, 32767) for v in want)
            history.append(want)
        elif f[:1] == ["T"] and len(history) > 2 and "x" not in f[1]:
            # audio_i2s loads at the LRCK edge that also asks for the next output: it sends the previous one
            v = (s16(int(f[1][:4], 16)), s16(int(f[1][4:], 16)))
            sent += 1
            bad += v != history[-1]
    return outputs, sent, bad, clipped, steered


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seeds", type=int, default=8)
    ap.add_argument("--count", type=int, default=6000)
    ap.add_argument("--mutants", action="store_true")
    args = ap.parse_args()
    work = ROOT / "build/sim_audio/rtl"
    build(work, RTL.read_text())
    with cf.ThreadPoolExecutor(os.cpu_count()) as pool:
        res = list(pool.map(lambda s: run(work, s, args.count), range(1, args.seeds + 1)))
    total = [sum(c) for c in zip(*res)]
    print("outputs %d, transmitted %d, mismatches %d, saturated %d, position steered %d" % tuple(total))
    ok = total[2] == 0 and min(total[0], total[1], total[3], total[4]) > 0
    if args.mutants:
        def mutant(item):
            name, (old, new) = item
            text = RTL.read_text()
            assert text.count(old) == 1, name
            w = ROOT / "build/sim_audio" / name.replace(" ", "_")
            build(w, text.replace(old, new))
            # long enough for the clocks' alignment to cross phase boundaries, where the predictor acts
            return name, sum(run(w, seed, 12000)[2] for seed in (1, 23))
        with cf.ThreadPoolExecutor(os.cpu_count()) as pool:
            for name, bad in pool.map(mutant, MUTANTS.items()):
                print("mutant %-20s mismatches %d %s" % (name, bad, "(caught)" if bad else "NOT CAUGHT"))
                ok &= bad > 0
    print("PASS" if ok else "FAIL")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
