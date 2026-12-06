# SPDX-License-Identifier: GPL-3.0-or-later
# Idea and instance format from Frazilpop/X68000-Pocket (make_instances.py, GPL-3.0), reduced to this core's seven disk slots.
"""Write one instance JSON per game folder, so the Pocket lists each game and starts it with its disks mounted.

    python tools/make_instances.py <sd card root> [core folder name]

A game is a folder in <card>/Assets/x68000/common holding .dim/.xdf/.hdm/.d88 images. Its disks go to data slots
1, 2, 9..13 (seven at most; the rest are left to the menu), the boot disk (the one with HUMAN.SYS) first. The instances go to
<card>/Assets/x68000/<core folder name> (default: uniplexed.MillieX68000). Existing files that differ are
rewritten; nothing is deleted.
"""
import json, os, sys

EXT = ('.dim', '.xdf', '.hdm', '.d88')
SLOTS = (1, 2, 9, 10, 11, 12, 13)   # the set's seven disk slots in pocket/x68000/data.json, in set order


def has_human(path):
    """True if the first root-directory sector of a 2HD Human68k disk has a HUMAN   SYS entry (the disk boots).

    Offsets from Frazilpop/X68000-Pocket fz_disk.sv (GPL-3.0): the root directory is 0x1400 into the disk
    (1 boot + 2 x 2 FAT sectors of 1024 bytes); a DIM has a 256-byte header, recognised by a size 256 over a
    whole number of sectors. Only the first 512 bytes (16 entries) are searched, as the core does. D88 -> False.
    """
    if path.lower().endswith('.d88'):
        return False
    size = os.path.getsize(path)
    base = 0x1400 + (256 if size & 0x100 else 0)
    if size < base + 512:
        return False
    with open(path, 'rb') as f:
        f.seek(base)
        sec = f.read(512)
    return any(sec[o:o + 11] == b'HUMAN   SYS' for o in range(0, 512, 32))


def main(root, core='uniplexed.MillieX68000'):
    common = os.path.join(root, 'Assets', 'x68000', 'common')
    out = os.path.join(root, 'Assets', 'x68000', core)
    assert os.path.isdir(common), f'no {common}'
    n = 0
    for folder, dirs, files in os.walk(common):
        dirs.sort()
        rel = os.path.relpath(folder, common).replace(os.sep, '/')
        disks = sorted(f for f in files if f.lower().endswith(EXT))
        if rel == '.' or not disks:
            continue
        # the boot disk goes first when file 1 lacks HUMAN.SYS and exactly one other file has it
        boot = [d for d in disks if has_human(os.path.join(folder, d))]
        if len(boot) == 1 and boot[0] != disks[0]:
            disks.remove(boot[0])
            disks.insert(0, boot[0])
        if len(disks) > len(SLOTS):
            print(f'{rel}: {len(disks)} disks, only the first {len(SLOTS)} are mounted; the menu loads the rest')
        inst = {'instance': {'magic': 'APF_VER_1', 'data_path': rel + '/',
                             'data_slots': [{'id': i, 'filename': f} for i, f in zip(SLOTS, disks)],
                             'memory_writes': []}}
        path = os.path.join(out, *rel.split('/')) + '.json'
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, 'w', encoding='utf-8', newline='\n') as f:
            json.dump(inst, f, indent=2, ensure_ascii=False)
        n += 1
    print(f'{n} instances in {out}')


def selftest():
    import contextlib, io, tempfile
    out = io.StringIO()

    def img(human, dim=False, size=1261568):
        data = bytearray(size + (256 if dim else 0))
        if human:
            o = (256 if dim else 0) + 0x1400 + 3 * 32
            data[o:o + 11] = b'HUMAN   SYS'
        return bytes(data)

    def run(files):
        with tempfile.TemporaryDirectory() as t:
            g = os.path.join(t, 'Assets', 'x68000', 'common', 'Game')
            os.makedirs(g)
            for name, data in files.items():
                open(os.path.join(g, name), 'wb').write(data)
            with contextlib.redirect_stdout(out):
                main(t, 'x.y')
            d = json.load(open(os.path.join(t, 'Assets', 'x68000', 'x.y', 'Game.json')))['instance']
            assert d['data_path'] == 'Game/'
            return [(s['id'], s['filename']) for s in d['data_slots']]

    z = lambda n: {f'{c}.xdf': img(False) for c in n}
    # name order, plain files and non-disk files ignored
    r = run({'b.dim': b'', 'a.dim': b'', 'c.hdm': b'', 'readme.txt': b''})
    assert r == [(1, 'a.dim'), (2, 'b.dim'), (9, 'c.hdm')], r
    assert run(z('abcd')) == [(1, 'a.xdf'), (2, 'b.xdf'), (9, 'c.xdf'), (10, 'd.xdf')]
    # more than seven: seven written
    assert [i for i, _ in run(z('abcdefghi'))] == [1, 2, 9, 10, 11, 12, 13]
    assert '9 disks, only the first 7' in out.getvalue()
    # boot disk moves to the front, the rest keep name order
    f = z('abcd'); f['c.xdf'] = img(True)
    assert [n for _, n in run(f)] == ['c.xdf', 'a.xdf', 'b.xdf', 'd.xdf']
    # file 1 already boots: unchanged
    f = z('abcd'); f['a.xdf'] = img(True)
    assert [n for _, n in run(f)] == ['a.xdf', 'b.xdf', 'c.xdf', 'd.xdf']
    # two with HUMAN.SYS: name order
    f = z('abcd'); f['b.xdf'] = img(True); f['c.xdf'] = img(True)
    assert [n for _, n in run(f)] == ['a.xdf', 'b.xdf', 'c.xdf', 'd.xdf']
    # DIM with a 256-byte header, same rule; HDM same as XDF
    f = {f'{c}.dim': img(False, True) for c in 'abc'}; f['c.dim'] = img(True, True)
    assert [n for _, n in run(f)] == ['c.dim', 'a.dim', 'b.dim']
    f = {'a.hdm': img(False), 'b.hdm': img(True)}
    assert [n for _, n in run(f)] == ['b.hdm', 'a.hdm']
    # D88: name order
    f = {f'{c}.d88': img(False) for c in 'abc'}; f['c.d88'] = img(True)
    assert [n for _, n in run(f)] == ['a.d88', 'b.d88', 'c.d88']


if __name__ == '__main__':
    if sys.argv[1:] == ['--selftest']:
        selftest()
    else:
        main(*sys.argv[1:3])
