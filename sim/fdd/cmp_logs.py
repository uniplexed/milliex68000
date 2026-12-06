# SPDX-License-Identifier: GPL-3.0-or-later
# Compare two testbench logs (tb_fdu, e.g. DUT=0 against DUT=1) event by event: same events, same
# values (data byte count, result bytes), and the time of each event from its command's start.
# python cmp_logs.py <a.txt> <b.txt> [tolerance_us]
import sys


def load(p):
    ev, t0 = [], 0
    for line in open(p):
        t, rest = line.split(" ", 1)
        t = int(t)
        if rest.startswith("CMD") or rest.startswith("READY"):
            t0 = t
        ev.append((t - t0, rest.strip()))
    return ev


a, b = load(sys.argv[1]), load(sys.argv[2])
tol = float(sys.argv[3]) if len(sys.argv) > 3 else 1e9
bad = 0
for i in range(max(len(a), len(b))):
    ea = a[i] if i < len(a) else (0, "<missing>")
    eb = b[i] if i < len(b) else (0, "<missing>")
    dt = (ea[0] - eb[0]) / 1000.0
    flag = ""
    if ea[1] != eb[1]:
        flag, bad = "VALUE", bad + 1
    elif abs(dt) > tol:
        flag, bad = "TIME", bad + 1
    print("%-44s %-44s dt=%9.2f us %s" % (ea[1][:44], eb[1][:44], dt, flag))
print("mismatches:", bad)
