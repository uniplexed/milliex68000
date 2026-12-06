# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.

"""Check tools/fit_budget.py exit codes and output on inline fit summaries."""
import pathlib
import subprocess
import sys
import tempfile

TOOL = pathlib.Path(__file__).resolve().parent / "fit_budget.py"


def summary(alm, ram):
    return f"Logic utilization (in ALMs) : {alm} / 18,480\nTotal RAM Blocks : {ram} / 308\n"


def run(text):
    with tempfile.TemporaryDirectory() as d:
        p = pathlib.Path(d) / "x.fit.summary"
        p.write_text(text)
        r = subprocess.run([sys.executable, str(TOOL), str(p)], capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


rc, out = run(summary("28,729", 292))
assert rc == 1 and "OVER" in out, (rc, out)
rc, out = run(summary("16,600", 292))
assert rc == 0, (rc, out)
rc, out = run(summary("16,601", 292))
assert rc == 1, (rc, out)
rc, out = run("Total RAM Blocks : 292 / 308\n")
assert rc != 0, (rc, out)
print("test_fit_budget: OK")
