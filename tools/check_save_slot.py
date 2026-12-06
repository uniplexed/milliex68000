#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The SRAM save slot as x68_media and the top assume it: data.json against SAVE_INDEX and the bridge window."""
import json, pathlib, re, sys

root = pathlib.Path(__file__).resolve().parent.parent
slots = json.loads((root / "pocket/x68000/data.json").read_text(encoding="utf-8"))["data"]["data_slots"]
rtl = (root / "rtl/pocket/x68_media.sv").read_text(encoding="utf-8")
index = re.search(r"SAVE_INDEX\s*=\s*(?:\d+'d)?(\d+)", rtl)
at = [i for i, s in enumerate(slots) if s["id"] == 5]
want = {"nonvolatile": True, "address": "0x20000000", "size_maximum": "0x4000", "filename": "sram.sav"}
bad = []
if not index or at != [int(index.group(1))]:
    bad.append(f"slot 5 at data.json position {at}, x68_media SAVE_INDEX {index and index.group(1)}")
if at:
    s = slots[at[0]]
    bad += [f"slot 5 {k} = {s.get(k)!r}, expected {v!r}" for k, v in want.items() if s.get(k) != v]
    if s.get("deferload"):
        bad.append("slot 5 is deferload: APF would not load it")
print("\n".join("FAIL " + b for b in bad) if bad else "save slot OK")
sys.exit(1 if bad else 0)
