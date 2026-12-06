# SPDX-License-Identifier: GPL-3.0-or-later
# Compare the two sides of tb_lockstep (dir a: fdu, dir b: upstream FDCs + diskemu): the
# transcripts command by command, with the accepted differences of docs/fit-log.md masked, and
# the images each side wrote back. Exit 0 when they agree.
# python cmp_lockstep.py <side0 dir> <side1 dir>
import os
import sys
from collections import Counter

MASKHITS = Counter()  # how often each accepted difference was applied


def parse(line):
    # @<us>: start time, @P<n>: the bench's model of the drive's cylinder; neither is compared
    p = [int(x[2:]) for x in line.split() if x.startswith("@P")]
    f = [x for x in line.split() if not x.startswith("@")]
    w = [x[2:] for x in line.split() if x.startswith("@W")]  # the bytes a write moved (fdu side)
    rec = {"k": f[0], "name": f[1], "line": line.rstrip(), "pcn": p[0] if p else 0,
           "w": bytes.fromhex(w[0]) if w else None}
    i = f.index("I1") if "I1" in f else f.index("I0")
    rec["cmd"] = f[3:i]
    rec["int"] = f[i]
    j = f.index("D")
    rec["res"] = f[i + 1 + 1:j]
    rec["n"] = f[j + 1]
    rec["data"] = f[j + 2] if len(f) > j + 2 and f[j + 2] != "TIMEOUT" else ""
    rec["timeout"] = f[-1] == "TIMEOUT"
    return rec


def load(p):
    recs, end = [], False
    for line in open(p):
        if line.startswith("END"):
            end = True
        elif line.strip():
            recs.append(parse(line))
    return recs, end


LAST_CYL = 76  # test.d88: cylinders 0..76
XFER = ("READ", "READDEL", "READDIAG", "WRITE", "WRITEDEL", "SCANEQ", "SCANLOW", "SCANHIGH", "PREREAD")


def diag_track_differs(a):
    """The Read Diagnostic's track holds IDs that do not compare with the command in C, H or N."""
    c, h, n = (int(a["cmd"][i], 16) for i in (2, 3, 5))
    hd = (int(a["cmd"][1], 16) >> 2) & 1
    return c != a["pcn"] or h != hd or n != 3 or (a["pcn"] == 5 and hd == 0)


def d88_tracks(img):
    """{track: [(C, H, R, N, deleted, status, data), ...]} in the image's (and the rotation's) sector order."""
    out = {}
    for t in range(164):
        p = img[0x20 + 4 * t] | img[0x21 + 4 * t] << 8 | img[0x22 + 4 * t] << 16
        if p == 0 or p + 16 > len(img):
            continue
        secs = []
        for _ in range(img[p + 4] | img[p + 5] << 8):
            sz = img[p + 14] | img[p + 15] << 8
            secs.append((img[p], img[p + 1], img[p + 2], img[p + 3], img[p + 7] == 0x10, img[p + 8],
                         bytes(img[p + 16:p + 16 + sz])))
            p += 16 + sz
        out[t] = secs
    return out


def data_crc(mark, data):
    """CCITT CRC of an MFM data field: A1 A1 A1, the mark, the data."""
    crc = 0xFFFF
    for byte in bytes([0xA1, 0xA1, 0xA1, mark]) + data:
        crc ^= byte << 8
        for _ in range(8):
            crc = (crc << 1) ^ 0x1021 if crc & 0x8000 else crc << 1
        crc &= 0xFFFF
    return bytes([crc >> 8, crc & 0xFF])


# Read Diagnostic tracks as the drive held them at a command; set by the main program
# (track_at(record) -> list of sectors, [] past the image, or None when the bench cannot know them)
DIAG = {"track_at": lambda a: None}


def diag_by_rule(a, ra):
    """fdu's Read Diagnostic result and data as the datasheet's Read a Track gives them on the track it read:
    every sector from the index, EOT of them, each cut or padded to the command's N; ND for an ID that does not
    compare (R counted up from the command's), WC for another C, CM for a deleted mark, DE/DD for a stored size
    that is not N's or a data CRC error; TC on the last byte (the bench), so IC=00 and the EOT result ID."""
    secs = DIAG["track_at"](a)
    if not secs:
        return False
    st = [int(x, 16) for x in ra[:3]]
    c, h, r, n, eot = (int(a["cmd"][i], 16) for i in (2, 3, 4, 5, 6))
    size = 128 << min(n, 7)
    data, nd, wc, cm, dd = bytearray(), False, False, False, False
    for j in range(eot):
        sc, sh, sr, sn, dl, status, d = secs[j % len(secs)]
        nd |= (sc, sh, sr, sn) != (c, h, (r + j) & 0xFF, n)
        wc |= sc != c
        cm |= dl
        dd |= len(d) != size or status == 0xB0
        data += (d + data_crc(0xF8 if dl else 0xFB, d) + bytes([0x4E]) * size)[:size]
    return (st[0] == int(a["cmd"][1], 16) & 0x07                          # IC=00, HD, US
            and st[1] == 0x04 * nd | 0x20 * dd                              # ND, DE
            and st[2] == 0x40 * cm | 0x20 * dd | 0x10 * wc                  # CM, DD, WC
            and int(a["n"]) == eot * size and a["data"] == data.hex().upper()
            and ra[3:] == ["%02X" % ((c + 1) & 0xff), a["cmd"][3], "01", a["cmd"][5]])


def accepted(a, b, prev="", lastmt=0):
    """Masks for the accepted differences (docs/fit-log.md, "Floppy: accepted differences").
    a: fdu, b: upstream. Returns (a, b) with exactly the accepted field made equal."""
    ra, rb = list(a["res"]), list(b["res"])
    m = ""
    st = lambda r, i: int(r[i], 16) if len(r) > i else -1
    # 14. Wrong cylinder: fdu sets WC (and BC for C=FF) with ND when an ID read during the search holds a C
    #     other than the command's (datasheet ST2); FDCs never sets them. Accepted only for a command whose
    #     C differs from the cylinder the head is on.
    wc = 0
    if (a["name"] in XFER and len(a["cmd"]) > 2 and int(a["cmd"][2], 16) != a["pcn"] and st(ra, 1) & 0x04
            and st(ra, 2) & 0x10 and st(rb, 2) & 0x12 == 0):
        wc = st(ra, 2) & 0x12
        rb[2] = "%02X" % (st(rb, 2) | wc)
        MASKHITS["#14"] += 1
    old = (list(rb), b["n"], b["data"])  # after #14, so a later mask counts only its own change
    # 1. Write ID: the result's C, H, R, N (datasheet: the ID bytes of a Format result have no meaning;
    #    they are what the previous command left)
    if a["name"] == "WRITEID" and len(ra) == 7 and len(rb) == 7 and ra[:3] == rb[:3]:
        rb[3:] = ra[3:]
        m = "#1"
    # 2. a sector missed on a track that has IDs: fdu ND alone, upstream ND+MA (task-5 ruling)
    elif a["pcn"] <= LAST_CYL and st(ra, 1) == 0x04 and st(rb, 1) == 0x05 and ra[0] == rb[0]:
        rb[1] = ra[1]
        m = "#2"
    # 3. no matching ID (or no ID at all): fdu IC=01 with ND and/or MA after the index count,
    #    upstream IC=11 (FDCs's 800 ms ready watchdog ends the command first; the drive stayed ready)
    #    ST2 too, but only fdu's MD/CM verdict (FDCs stopped before making it; WC/BC per #14) on an
    #    upstream ST2 without them, and a Read ID's leftover C, H, R, N
    elif (st(rb, 0) >> 6 == 3 and st(ra, 0) >> 6 == 1 and st(ra, 1) & 0x05 and st(ra, 1) & ~0x05 == 0
          and st(rb, 1) == 0 and (st(ra, 0) & 0x3f) == (st(rb, 0) & 0x3f)
          and st(ra, 2) & ~(0x41 | wc) & 0xff == 0 and st(rb, 2) & ~(0x40 | wc) & 0xff == 0):
        rb[0], rb[1] = ra[0], ra[1]
        if len(rb) > 2:
            rb[2] = ra[2]
        if a["name"] == "READID" and len(ra) == 7 and len(rb) == 7:
            rb[3:] = ra[3:]
        m = "#3"
    # 4. Scan (Equal, Low or High) not satisfied: fdu compares the whole sector and ends with SN, IC=00 (datasheet);
    #    upstream FDCs ends at the first unequal byte with IC=01 and no flag (DMA count and the result
    #    ID, which FDCs leaves at the failing sector, differ too)
    elif (a["name"].startswith("SCAN") and st(ra, 0) >> 6 == 0 and st(ra, 1) == 0 and st(ra, 2) & ~0x40 == 0x04
          and st(rb, 0) >> 6 == 1 and st(rb, 1) == 0 and st(rb, 2) in (0, st(ra, 2) & 0x40)
          and (st(ra, 0) & 0x3f) == (st(rb, 0) & 0x3f)):
        rb = list(ra)  # ST0, ST2 and the result ID (FDCs aborted before updating it)
        b["n"] = a["n"]
        m = "#4"
    # 5. removed (fix round 4): its case is #15's (FDCs's MT kept from an earlier command)
    # 6. Read Deleted Data, ST2 CM: set when the data mark is the one the command does not look for
    #    (task 5 ruling, datasheet); FDCs sets CM on a deleted mark whatever the command
    elif (a["name"] == "READDEL" and len(ra) == 7 and len(rb) == 7 and ra[:2] == rb[:2]
          and st(ra, 2) ^ st(rb, 2) == 0x40 and ra[3:] == rb[3:]):
        rb[2] = ra[2]
        m = "#6"
    # 7. Read Diagnostic: fdu reads EOT sectors counted from the index; FDCs stops with EN when its R
    #    register reaches EOT (fewer bytes, a prefix of fdu's)
    elif (a["name"] == "READDIAG" and not diag_track_differs(a) and st(rb, 0) >> 6 == 1 and st(rb, 1) == 0x80
          and st(rb, 2) & ~0x40 == 0
          and int(b["n"]) < int(a["n"]) and a["data"].startswith(b["data"])):
        rb = list(ra)
        b["n"], b["data"] = a["n"], a["data"]
        m = "#7"
    # 8. Scan satisfied before EOT: fdu ends at the satisfying sector (datasheet), FDCs scans on to EOT
    #    (FDCs may meet a deleted sector on the way: its ST2 gains CM)
    elif (a["name"].startswith("SCAN") and ra[:2] == rb[:2] and st(rb, 2) in (st(ra, 2), st(ra, 2) | 0x40)
          and st(ra, 0) >> 6 == 0
          and (st(ra, 2) & 0x08 or (a["name"] != "SCANEQ" and st(ra, 2) & 0x0c == 0))
          and int(b["n"]) > int(a["n"])):
        rb = list(ra)
        b["n"] = a["n"]
        m = "#8"
    # 9. MT read from head 0: fdu goes on at head 1 R=1 to EOT (datasheet); FDCs ends with EN at head 0's
    #    EOT (fewer bytes, a prefix of fdu's)
    elif (a["name"] in ("READ", "READDEL") and int(a["cmd"][0], 16) & 0x80 and not int(a["cmd"][1], 16) & 0x04
          and st(rb, 0) >> 6 == 1 and st(rb, 1) == 0x80 and st(rb, 2) & ~0x40 == 0
          and a["data"].startswith(b["data"])
          and (int(b["n"]) < int(a["n"]) or (st(ra, 0) & 0x04 and st(ra, 1) & 0x05 and st(ra, 1) & ~0x05 == 0))):
        rb = list(ra)
        b["n"], b["data"] = a["n"], a["data"]
        m = "#9"
    # 10. MT write ended at a head's EOT: FDCs flips its head select when the last CRC byte is queued,
    #     before the interrupt, so ST0 HD shows the other head (fdu: the head written last)
    elif (a["name"] in ("WRITE", "WRITEDEL") and int(a["cmd"][0], 16) & 0x80 and len(ra) == 7
          and len(rb) == 7 and st(ra, 0) ^ st(rb, 0) == 0x04 and ra[1:] == rb[1:]):
        rb[0] = ra[0]
        m = "#10"
    # 11. Scan Low/High: fdu requires every byte to meet the condition (datasheet: byte by byte); FDCs
    #     decides on the first unequal byte, so fdu reports SN where FDCs reports none
    elif (a["name"] in ("SCANLOW", "SCANHIGH") and len(ra) == 7 and len(rb) == 7 and ra[:2] == rb[:2]
          and st(ra, 2) ^ st(rb, 2) == 0x04 and st(ra, 2) & 0x04 and ra[3:] == rb[3:]):
        rb[2] = ra[2]
        m = "#11"
    # 12. Read ID not right after a one-sector read (the Format fallback, a second Read ID): the ID
    #     under the head depends on each side's rotation phase, which the bench does not align
    elif (a["name"] == "READID" and prev != "PREREAD" and len(ra) == 7 and len(rb) == 7
          and ra[:5] == rb[:5]):
        rb[5:] = ra[5:]
        m = "#12"
    # 15. Read Diagnostic after an MT command: FDCs keeps the previous command's MT (Read Diagnostic has no MT
    #     bit), so at EOT its result ID follows the MT table (head 0: C, H=1, R=01; head 1: C+1, H=0, R=01);
    #     fdu follows the datasheet: C+1, H unchanged, R=01
    elif (a["name"] == "READDIAG" and lastmt and len(ra) == 7 and len(rb) == 7 and ra[1:3] == rb[1:3]
          and st(ra, 0) ^ st(rb, 0) in (0, 0x04) and ra[5:] == rb[5:] and ra[5] == "01"
          and int(ra[3], 16) == (int(a["cmd"][2], 16) + 1) & 0xff and ra[4] == a["cmd"][3]
          and ((a["cmd"][3] == "00" and rb[3] == a["cmd"][2] and rb[4] == "01")
               or (a["cmd"][3] == "01" and rb[3] == ra[3] and rb[4] == "00"))):
        rb = list(ra)
        m = "#15"
    # 16. Read Diagnostic on a track whose IDs do not compare in C, H or N (or test.d88's C5 H0, with N=1 sectors
    #     and a data CRC error): fdu reads every sector from the index (datasheet: ND for a non-comparing ID, WC for
    #     another C, DE/DD for a CRC error or a size mismatch, and the read goes on); FDCs only takes sectors whose
    #     C, H and N compare, so it ends with ND/MA, the watchdog, or EN after other bytes. fdu's result is checked
    #     against that rule here, not taken whole.
    elif (a["name"] == "READDIAG" and len(ra) == 7 and len(rb) == 7 and st(rb, 0) >> 6 != 0
          and diag_track_differs(a) and diag_by_rule(a, ra)):
        rb = list(ra)
        b["n"], b["data"] = a["n"], a["data"]
        m = "#16"
    b["res"] = rb
    if m and old != (rb, b["n"], b["data"]):
        MASKHITS[m] += 1
    return a, b


def short(r):
    s = r["line"]
    return s if len(s) < 160 else s[:160] + "..."


def make_track_at(recs):
    """A Read Diagnostic's track as the run left it: test.d88 as mk_images builds it, with every earlier write
    of the run (fdu's transcript: Write ID, Write (Deleted) Data, scrubs, and the bytes they moved) applied as
    the datasheet has it. None when a write's bytes are not in the transcript (an older bench)."""
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import mk_images
    first = d88_tracks(mk_images.test_d88())

    def write(trk, r):
        cmd = [int(x, 16) for x in r["cmd"]]
        hd, w = (cmd[1] >> 2) & 1, r["w"]
        if r["name"] == "WRITEID":
            if int(r["res"][0], 16) >> 6 == 0:
                size = 128 << cmd[2]
                trk[hd] = [(w[4 * i], w[4 * i + 1], w[4 * i + 2], w[4 * i + 3], False, 0, bytes([cmd[5]]) * size)
                           for i in range(cmd[3])]
            return
        c, h, rr, n, eot = cmd[2], cmd[3], cmd[4], cmd[5], cmd[6]
        size = 128 << min(n, 7)
        dl = r["name"] == "WRITEDEL"
        slots = [(hd, h, x) for x in range(rr, eot + 1)]
        if cmd[0] & 0x80 and hd == 0:
            slots += [(1, 1, x) for x in range(1, eot + 1)]
        for j in range(len(w) // size):
            head, hh, x = slots[j]
            secs = trk[head]
            i = next((i for i, sc in enumerate(secs) if sc[:4] == (c, hh, x, n)), None)
            if i is None:
                return  # the write stopped there (fdu's result says why)
            secs[i] = secs[i][:4] + (dl, 0x10 if dl else 0, w[j * size:(j + 1) * size])

    def track_at(a):
        u, hd = int(a["cmd"][1], 16) & 1, (int(a["cmd"][1], 16) >> 2) & 1
        if a["pcn"] > LAST_CYL:
            return []
        t0 = a["pcn"] * 2
        trk = [list(first.get(t0, [])), list(first.get(t0 + 1, []))]
        for r in recs[:DIAG["k"]]:
            if (r["name"] in ("WRITE", "WRITEDEL", "SCRUB", "WRITEID") and len(r["cmd"]) > 1
                    and int(r["cmd"][1], 16) & 1 == u and r["pcn"] == a["pcn"] and int(r["n"])):
                if r["w"] is None:
                    return None
                write(trk, r)
        return trk[hd]

    def final():
        """Every track of both drives after the whole run: {(unit, track): sectors}, None without @W bytes."""
        state = {(u, t): list(v) for u in (0, 1) for t, v in first.items()}
        for r in recs:
            if r["name"] in ("WRITE", "WRITEDEL", "SCRUB", "WRITEID") and len(r["cmd"]) > 1 and int(r["n"]):
                if r["w"] is None:
                    return None
                if r["pcn"] > LAST_CYL:
                    continue
                u, t0 = int(r["cmd"][1], 16) & 1, r["pcn"] * 2
                trk = [state.get((u, t0), []), state.get((u, t0 + 1), [])]
                write(trk, r)
                state[(u, t0)], state[(u, t0 + 1)] = trk
        return state
    track_at.final = final
    return track_at


def scrubchk_ok(a):
    """The one-sector read before a scrub: fdu's copy must be what the run last wrote there (or the image's
    original), with the status that sector's mark and CRC give. Upstream's copy is the damaged one."""
    secs = DIAG["track_at"](a)
    if not secs:
        return False
    c, h, r, n = (int(a["cmd"][i], 16) for i in (2, 3, 4, 5))
    sec = next((x for x in secs if x[:4] == (c, h, r, n)), None)
    if sec is None:
        return False
    size = 128 << min(n, 7)
    dl, status, d = sec[4], sec[5], sec[6]
    bad = status == 0xB0 or len(d) != size
    st = [int(x, 16) for x in a["res"][:3]]
    hdus = int(a["cmd"][1], 16) & 0x07
    return (len(a["res"]) == 7 and st[0] == (0x40 if bad else 0) | hdus and st[1] == (0x20 if bad else 0)
            and st[2] == (0x40 if dl else 0) | (0x20 if bad else 0) and int(a["n"]) == size
            and a["data"] == (d + data_crc(0xF8 if dl else 0xFB, d) + bytes([0x4E]) * size)[:size].hex().upper())


da, db = sys.argv[1], sys.argv[2]
a, enda = load(da + "/ls0.log")
b, endb = load(db + "/ls1.log")

DIAG["track_at"] = make_track_at(a)
bad = 0
lastmt = 0  # MT of the last command that loads it (FDCs keeps it through a Read Diagnostic)
MTCMDS = ("READ", "READDEL", "WRITE", "WRITEDEL", "SCANEQ", "SCANLOW", "SCANHIGH", "PREREAD", "SCRUB")
for i in range(max(len(a), len(b))):
    if i >= len(a) or i >= len(b):
        print("MISSING command %d on %s" % (i + 1, "fdu" if i >= len(a) else "upstream"))
        bad += 1
        break
    DIAG["k"] = i
    if a[i]["name"] == "SCRUBCHK" and b[i]["name"] == "SCRUBCHK" and a[i]["cmd"] == b[i]["cmd"]:
        MASKHITS["scrubchk"] += 1
        if not scrubchk_ok(a[i]):
            bad += 1
            print("SCRUBCHK %s: fdu's copy is not what the run wrote there" % a[i]["k"])
            print(" fdu      %s" % short(a[i]))
        continue
    x, y = accepted(dict(a[i]), dict(b[i]), a[i - 1]["name"] if i else "", lastmt)
    if a[i]["name"] in MTCMDS and a[i]["cmd"]:
        lastmt = int(a[i]["cmd"][0], 16) >> 7
    if x["timeout"] or y["timeout"]:
        print("TIMEOUT\n fdu      %s\n upstream %s" % (short(x), short(y)))
        bad += 1
        break
    diff = [f for f in ("name", "cmd", "int", "res", "n", "data") if x[f] != y[f]]
    if diff:
        bad += 1
        if bad <= 20:
            print("MISMATCH %s in %s\n fdu      %s\n upstream %s" % (x["k"], ",".join(diff), short(x), short(y)))
            if "data" in diff and x["n"] == y["n"]:
                p = next(k for k in range(len(x["data"])) if x["data"][k] != y["data"][k]) // 2
                print(" first data difference at byte %d" % p)
if not (enda and endb):
    print("transcript without END:", "fdu" if not enda else "upstream")
    bad += 1
def deleted_status_offsets(img):
    """{offset of the D88 status byte: (track, R)} of every sector whose header has the deleted mark (0x10)."""
    out = {}
    for t in range(164):
        p = img[0x20 + 4 * t] | img[0x21 + 4 * t] << 8 | img[0x22 + 4 * t] << 16
        if p == 0 or p + 16 > len(img):
            continue
        n = img[p + 4] | img[p + 5] << 8
        for _ in range(n):
            if p + 16 > len(img):
                break
            if img[p + 7] == 0x10:
                out[p + 8] = (t, img[p + 2])
            p += 16 + (img[p + 14] | img[p + 15] << 8)
    return out


# (unit, D88 track, R) of every sector a write command may have reached: R..EOT, and with MT from
# head 0 also head 1's R=1..EOT
written = set()
for r in a:
    if r["name"] in ("WRITE", "WRITEDEL", "SCRUB") and len(r["cmd"]) > 6:
        c0, hd = int(r["cmd"][0], 16), int(r["cmd"][1], 16)
        u, h, eot = hd & 1, (hd >> 2) & 1, int(r["cmd"][6], 16)
        written |= {(u, r["pcn"] * 2 + h, x) for x in range(int(r["cmd"][4], 16), eot + 1)}
        if c0 & 0x80 and h == 0:
            written |= {(u, r["pcn"] * 2 + 1, x) for x in range(1, eot + 1)}
for u in (0, 1):
    try:
        ia = open("%s/img0_%d.txt" % (da, u)).read().split()
        ib = open("%s/img1_%d.txt" % (db, u)).read().split()
    except OSError as e:
        print("image missing:", e)
        bad += 1
        continue
    d = [i for i in range(max(len(ia), len(ib))) if i >= len(ia) or i >= len(ib) or ia[i] != ib[i]]
    # 13. D88 status of a deleted-mark sector the host never wrote: diskemu rewrites every header of a
    #     track it saves and gives deleted data status 0x10; fdu keeps the image's byte
    #     (a sector any write command of the run may have reached is excluded)
    dst = deleted_status_offsets([int(x) for x in ia])
    d13 = [i for i in d if i in dst and (u,) + dst[i] not in written and ia[i] in ("0", "16") and ib[i] in ("0", "16")]
    MASKHITS["#13"] += len(d13)
    d = [i for i in d if i not in d13]
    for i in d[:16]:
        print("IMAGE unit %d offset %d fdu %s upstream %s" % (u, i, ia[i] if i < len(ia) else "-",
                                                         ib[i] if i < len(ib) else "-"))
    if d:
        print("IMAGE unit %d: %d bytes differ" % (u, len(d)))
        bad += 1
# fdu's written-back images against the run's own record of every write (catches an fdu fault that a scrub
# rewrote on both sides before any compare saw it)
model = DIAG["track_at"].final()
if model is not None:
    for u in (0, 1):
        try:
            fimg = d88_tracks([int(x) for x in open("%s/img0_%d.txt" % (da, u)).read().split()])
        except OSError:
            continue
        diffs = [t for t in range(2 * (LAST_CYL + 1)) if fimg.get(t, []) != model.get((u, t), [])]
        for t in diffs[:8]:
            print("MODEL unit %d track %d (C%d H%d): fdu's image differs from the writes of the run" % (u, t, t // 2, t % 2))
        if diffs:
            print("MODEL unit %d: %d tracks differ" % (u, len(diffs)))
            bad += 1
# coverage: hits per command type, MT, head and fdu's termination class
hits = Counter()
for r in a:
    c0 = int(r["cmd"][0], 16) if r["cmd"] else 0
    ic = ("IC%d" % (int(r["res"][0], 16) >> 6)) if r["res"] and r["name"] not in ("SDS", "SPECIFY") else "-"
    hd = (int(r["cmd"][1], 16) >> 2) & 1 if len(r["cmd"]) > 1 else 0
    hits[r["name"]] += 1
    hits["%s MT%d" % (r["name"], c0 >> 7)] += r["name"] in ("READ", "READDEL", "WRITE", "WRITEDEL")
    if len(r["cmd"]) > 1:
        hits["%s drive%d" % (r["name"], int(r["cmd"][1], 16) & 1)] += 1
    hits["%s head%d" % (r["name"], hd)] += len(r["cmd"]) > 1
    hits["%s %s" % (r["name"], ic)] += 1
    st1 = int(r["res"][1], 16) if len(r["res"]) > 2 else 0
    st2 = int(r["res"][2], 16) if len(r["res"]) > 2 else 0
    for bit, n in ((0x80, "EN"), (0x20, "DE"), (0x04, "ND"), (0x02, "NW"), (0x01, "MA")):
        hits["ST1 " + n] += bool(st1 & bit)
    for bit, n in ((0x40, "CM"), (0x20, "DD"), (0x10, "WC"), (0x08, "SH"), (0x04, "SN")):
        hits["ST2 " + n] += bool(st2 & bit)
print("coverage:", ", ".join("%s=%d" % kv for kv in sorted(hits.items()) if kv[1]))
print("masks:", ", ".join("%s=%d" % (k, MASKHITS[k]) for k in sorted(MASKHITS, key=lambda k: int(k[1:])) if k[0] == "#"))
print("scrubs %d, scrub checks %d" % (sum(r["name"] == "SCRUB" for r in a), MASKHITS["scrubchk"]))
print("commands %d, mismatches %d" % (min(len(a), len(b)), bad))
sys.exit(1 if bad else 0)
