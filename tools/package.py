# SPDX-License-Identifier: GPL-3.0-or-later
"""SD card package of the core: python tools/package.py VERSION

Writes dist/uniplexed.MillieX68000Debug_VERSION.zip from synth/x68000/output_files/x68000.rbf and pocket/x68000: the
bit-reversed bitstream, the core's JSON files and the x68000 Platform entry. No ROM or disk image goes in: boot.rom
(MiSTer's X68000 boot.rom, 1 MB) goes in Assets/x68000/common/ on the card, and the tool checks none is packaged.
Layout and checks after NeoMillie's tools/package.py.
"""
import datetime
import json
import os
import pathlib
import re
import subprocess
import sys
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from make_icon import icon_bytes  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
AUTHOR, PLATFORM = "uniplexed", "x68000"
# PKG_NAME and PKG_RBF package another build as a core of its own (a bisection build next to the main one)
NAME = os.environ.get("PKG_NAME", "MillieX68000Debug")
# the release core (bitstream built with X68_RELEASE): no "Debug info" menu entry, no "(debug build)" description
RELEASE = NAME == "MillieX68000"
RBF = pathlib.Path(os.environ.get("PKG_RBF", ROOT / "synth/x68000/output_files/x68000.rbf"))
INTERACT_MAX = 11547     # bytes: the largest interact.json seen to load on a Pocket; 12,465 did not
# Core Settings entries the Pocket shows with this core's 5 reloadable data slots (seen 2026-12-01; APF caps
# interact + data menu entries at 20 combined): entries past this are silently dropped
INTERACT_SHOWN = 11
ALLOWED = {".json", ".rbf_r", ".bin"}


def bit_reverse(data):
    """The Pocket loads the bitstream with each byte's bits reversed (.rbf_r)."""
    table = bytes(int(f"{i:08b}"[::-1], 2) for i in range(256))
    return data.translate(table)


def members(version):
    core = f"{AUTHOR}.{NAME}"
    for p in sorted((ROOT / "pocket" / PLATFORM).glob("*.json")):
        data = p.read_text()
        if p.stem == PLATFORM:          # the Platform entry, not one of the core's files
            yield f"Platforms/{p.name}", data.encode()
            continue
        if p.name == "core.json":
            j = json.loads(data)
            j["core"]["metadata"]["version"] = version
            j["core"]["metadata"]["date_release"] = datetime.date.today().isoformat()
            j["core"]["metadata"]["shortname"] = NAME
            if RELEASE:
                m = j["core"]["metadata"]
                m["description"] = m["description"].replace(" (debug build)", "")
                assert "debug" not in m["description"].lower()
            data = json.dumps(j, indent=4)
        if p.name == "interact.json":
            # written with no white space: the Pocket's undocumented size limit (see INTERACT_MAX)
            j = json.loads(data)
            # owner's choice: the floppies default to turbo (value 0); bits 16:15 = XDF/DIM waits, bit 17 = D88 real
            fdd = next(x for x in j["interact"]["variables"] if x["name"] == "Floppy speed")
            turbo = next(o for o in fdd["options"] if o["name"] == "Turbo drives")
            assert fdd["options"][0] is turbo and int(turbo["value"], 16) == 0, "the floppies must default to turbo"
            # a list's defaultval is the option's index, not its value (fit-log F68): keep the default first, at 0
            for x in j["interact"]["variables"]:
                assert x["type"] != "list" or x["defaultval"] == 0 == int(x["options"][0]["value"], 16), x["name"]
            if RELEASE:
                v = j["interact"]["variables"]
                j["interact"]["variables"] = [x for x in v if x["name"] != "Debug info"]
                assert len(j["interact"]["variables"]) == len(v) - 1, "no single Debug info entry in interact.json"
            hidden = [x["name"] for x in j["interact"]["variables"][INTERACT_SHOWN:]]
            # the release must show every entry; the debug build may lose its last one
            assert not hidden if RELEASE else len(hidden) <= 1, f"menu entries the Pocket would not show: {hidden}"
            if hidden: print(f"note: not shown on the Pocket: {hidden}")
            data = json.dumps(j, separators=(",", ":"))
            assert len(data) <= INTERACT_MAX, f"interact.json is {len(data)} bytes, over {INTERACT_MAX}"
        json.loads(data)
        yield f"Cores/{core}/{p.name}", data.encode()
    yield f"Cores/{core}/icon.bin", icon_bytes()
    yield f"Cores/{core}/bitstream.rbf_r", bit_reverse(RBF.read_bytes())


def warn_upstream():
    """Say what upstream has committed since the pinned version; never fails the package."""
    sys.stdout.flush()
    try:
        subprocess.run([sys.executable, str(ROOT / "tools" / "check_upstream.py")], timeout=90)
    except (OSError, subprocess.TimeoutExpired) as e:
        print(f"upstream check: COULD NOT CHECK ({e})")


def main(argv):
    if len(argv) != 1 or not re.fullmatch(r"\d+\.\d+\.\d+", argv[0]):
        sys.exit("usage: package.py VERSION (digits only: a core versioned 0.2.0-gate did not list on the Pocket)")
    out = ROOT / "dist" / f"{AUTHOR}.{NAME}_{argv[0]}.zip"
    out.parent.mkdir(exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for name, data in members(argv[0]):
            if pathlib.PurePosixPath(name).suffix not in ALLOWED:
                sys.exit(f"package: {name} has no place in the package")
            z.writestr(name, data)
    with zipfile.ZipFile(out) as z:
        assert z.testzip() is None
        names = z.namelist()
    assert f"Cores/{AUTHOR}.{NAME}/bitstream.rbf_r" in names and f"Platforms/{PLATFORM}.json" in names
    assert not [x for x in names if x.startswith("Assets/")], "ROM or disk folder in the package"
    # shared by every core of the platform: shipping one replaces theirs, on the card and in the openFPGA library
    assert f"Platforms/_images/{PLATFORM}.bin" not in names, f"the {PLATFORM} image is not ours to replace"
    print(f"{out} {out.stat().st_size} bytes, {len(names)} files")
    if RELEASE:
        warn_upstream()
    return 0


if __name__ == "__main__":
    assert bit_reverse(b"\x01\x80\x0f") == b"\x80\x01\xf0"
    sys.exit(main(sys.argv[1:]))
