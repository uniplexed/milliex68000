# SPDX-License-Identifier: GPL-3.0-or-later
"""Check a Quartus map report for power-up faults that no RTL bench can see.

1. Any removed-register line naming cram_burst as "Stuck" fails (PSRAM1's init FSM, Task 9 review C2).
2. Every extracted state machine: the all-zero row of its encoding table is the state the register powers up in.
   It must be the state the source initialiser names (Verilog "reg state = S_X", VHDL ":= S_X", or the type's
   first literal when a VHDL signal has none). Quartus takes the state a reset branch assigns as the power-up state
   and drops the initialiser, so the two can differ silently. A mismatch passes only when the module's source
   carries a comment "check_map: <register> <why>" saying the reset state is the intended power-up.
   Verilog registers without an initialiser name no state and are listed, not checked.

usage: python tools/check_map.py synth/x68000/output_files/x68000.map.rpt
Prints one line per state machine and "checks N failures F"; exit 0 only if N > 0 and F = 0.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC_DIRS = [ROOT / 'rtl', ROOT / 'upstream' / 'X68000_MiSTer' / 'rtl', ROOT / 'build' / 'jt51',
            pathlib.Path(r'C:\altera_lite\25.1std\quartus\libraries\megafunctions')]
# cram_burst registers that are constant by design: tv_burst drives addr = {5'd0, 18-bit word address}
# (tv_burst.sv:189-207), TVRAM's 512 KB on die 0, so CE1# (die 1) is never selected and A[21:18] carry only the BCR
# write's A19 (cram_burst.sv S_CFG). Anything else stuck in cram_burst fails.
CRAM_STUCK_OK = {
    'cram_ce1_n': 'TVRAM is on die 0 only',
    'cram_a[18]': 'word addresses below 2^18; A[21:20] merge into it',
}
# Mismatches in upstream sources, which stay unedited (submodule): the justification lives here instead of at the FSM.
# Each one is a VHDL signal with no initialiser (simulation starts at the type's first literal) whose reset branch
# names another state. Synthesis powers up in the reset state, which every one of them enters anyway: their rstn is
# X68K_top's srstn (MFP/KBCONV, SCC/MOUSECONV, and fdu -> fdu_fdc -> heademu), and srstn includes ldr_done, low from
# power-up until boot.rom is loaded (X68K_top.vhd:2316-2317), so each FSM sits in its reset state before it can act.
UPSTREAM_JUSTIFIED = {
    'kbconv|kbstate': 'KS_RESET is the rstn state (KBCONV.vhd:286-287); KS_IDLE is only the enum default',
    'mouseconv|ps2state': 'P2ST_INIT is the rstn state (MOUSECONV.vhd:159-160); P2ST_IDLE is only the enum default',
    'heademu|state': 'ST_IDLE is the rstn state with initseek=0, as fdu_fdc.vhd instantiates it (heademu.vhd:76-78)',
}
KEYWORDS = {'else', 'begin', 'end', 'assign', 'if', 'for', 'case', 'default', 'return', 'while', 'always',
            'initial', 'localparam', 'parameter', 'wire', 'output', 'input', 'inout'}


def strip_comments(text, vhdl):
    if vhdl:
        return re.sub(r'--[^\n]*', '', text)
    text = re.sub(r'//[^\n]*', '', re.sub(r'/\*.*?\*/', '', text, flags=re.S))
    return re.sub(r'\(\*\s*\w[^*]*\*\)', '', text)       # (* attributes *), not @(*)


def index_sources():
    """unit name (lowercase) -> (vhdl?, unit text without comments, raw unit text, whole file without comments)"""
    units = {}
    for d in SRC_DIRS:
        if not d.is_dir():
            continue
        for f in d.rglob('*'):
            if f.suffix.lower() not in ('.v', '.sv', '.vhd', '.vhdl'):
                continue
            raw = f.read_text(encoding='latin-1')
            vhdl = f.suffix.lower().startswith('.vhd')
            text = strip_comments(raw, vhdl)
            if vhdl:
                for m in re.finditer(r'\bentity\s+(\w+)\s+is\b', text, re.I):
                    units.setdefault(m.group(1).lower(), (True, text, raw, text))
            else:
                for m in re.finditer(r'\bmodule\s+(\w+)\b(.*?)\bendmodule\b', text, re.S):
                    units.setdefault(m.group(1).lower(), (False, m.group(0), raw, text))
    return units


def vhdl_type_first(name, texts):
    """First literal of an enumeration type, or of the element type of an array type."""
    for t in texts:
        m = re.search(r'\btype\s+%s\s+is\s*\(\s*(\w+)' % re.escape(name), t, re.I)
        if m:
            return m.group(1)
        m = re.search(r'\btype\s+%s\s+is\s+array\s*\(.*?\)\s*of\s+(\w+)' % re.escape(name), t, re.I | re.S)
        if m:
            return vhdl_type_first(m.group(1), texts)
    return None


def initial_state(reg, unit, all_texts):
    """('state name', None) | (None, 'reason')"""
    vhdl, text, _, ftext = unit
    if vhdl:
        m = re.search(r'\b(?:signal|variable)\s+(?:\w+\s*,\s*)*%s\s*(?:,\s*\w+\s*)*:\s*(\w+)[^;:]*?(?::=\s*([^;]+))?;'
                      % re.escape(reg), text, re.I)
        if not m:
            return None, 'declaration not found'
        if m.group(2):
            v = m.group(2).strip()
            o = re.match(r'\(\s*others\s*=>\s*(\w+)\s*\)$', v, re.I)
            return (o.group(1) if o else v), None
        first = vhdl_type_first(m.group(1), [ftext] + all_texts)
        return (first, None) if first else (None, 'type %s not found' % m.group(1))
    for m in re.finditer(r'\benum\b[^{;]*\{[^}]*\}\s*([^;]+);', text):      # enum {...} a, b = X;
        for decl in m.group(1).split(','):
            d = re.match(r'\s*(\w+)\s*(?:=\s*(\w+))?\s*$', decl)
            if d and d.group(1) == reg:
                return (d.group(2), None) if d.group(2) else (None, 'no initialiser')
    for m in re.finditer(r'^\s*(?:(\w+)\s+)+?(?:signed\s+)?(?:\[[^\]]+\]\s*)*(?:\w+\s*(?:\[[^\]]+\]\s*)*'
                         r'(?:=\s*[^,;]+)?,\s*)*\b%s\s*(?:\[[^\]]+\]\s*)*(=\s*([^,;]+))?\s*[,;]'
                         % re.escape(reg), text, re.M):
        if m.group(1) in KEYWORDS:
            continue
        if m.group(3):
            return m.group(3).strip(), None
        return None, 'no initialiser'
    return None, 'declaration not found'


def parse_fsms(lines):
    """[(path, {state: bits}, zero_state)] from the State Machine tables."""
    fsms = []
    i = 0
    while i < len(lines):
        m = re.match(r'; State Machine - \|(\S+)', lines[i])
        if not m or (fsms and fsms[-1][0] == m.group(1) and fsms[-1][3] == i - 1):
            i += 1
            continue
        path = m.group(1)
        j = i + 1
        while j < len(lines) and not lines[j].startswith('; Name'):
            j += 1
        rows = {}
        j += 2
        while j < len(lines) and lines[j].startswith(';'):
            cells = [c.strip() for c in lines[j].strip().strip(';').split(';')]
            rows[cells[0]] = ''.join(cells[1:])
            j += 1
        zero = [s for s, b in rows.items() if b and set(b) == {'0'}]
        fsms.append((path, rows, zero, i))
        i = j
    return fsms


def main(argv):
    if len(argv) != 1:
        sys.exit(__doc__)
    lines = pathlib.Path(argv[0]).read_text(encoding='latin-1').splitlines()
    checks = failures = 0

    checks += 1
    for l in lines:
        m = re.search(r'cram_burst:\w+\|(\S+).*Stuck', l)
        if not m:
            continue
        msg = re.sub(r'\s+', ' ', l.strip(' ;'))[:200]
        if m.group(1) in CRAM_STUCK_OK:
            print('ok   stuck by design (%s): %s' % (CRAM_STUCK_OK[m.group(1)], msg))
        else:
            print('FAIL stuck:', msg)
            failures += 1

    units = index_sources()
    all_texts = list({id(u[3]): u[3] for u in units.values()}.values())
    for path, rows, zero, _ in parse_fsms(lines):
        parts = path.split('|')
        reg = parts[-1]
        base = re.sub(r'\[\d+\]$', '', reg)
        owner = parts[-2].split(':')[0] if len(parts) > 1 else parts[0]
        name = '%s|%s' % (owner, reg)
        if len(zero) != 1:
            print('FAIL %-55s no single all-zero row (%d)' % (name, len(zero)))
            failures += 1
            continue
        got = zero[0].split('.', 1)[1]
        unit = units.get(owner.lower())
        if unit is None:
            print('FAIL %-55s source of %s not found' % (name, owner))
            failures += 1
            continue
        want, why = initial_state(base, unit, all_texts)
        checks += 1
        if want is None:
            if why == 'no initialiser':
                print('info %-55s powers up %s (no initialiser in source)' % (name, got))
                continue
            print('FAIL %-55s %s' % (name, why))
            failures += 1
            continue
        if want.lower() == got.lower():
            print('ok   %-55s powers up %s' % (name, got))
        elif re.search(r'check_map:\s*%s\b' % re.escape(base), unit[2]):
            print('just %-55s powers up %s, source says %s (justified at the source)' % (name, got, want))
        elif ('%s|%s' % (owner, base)).lower() in UPSTREAM_JUSTIFIED:
            print('just %-55s powers up %s, source says %s: %s'
                  % (name, got, want, UPSTREAM_JUSTIFIED[('%s|%s' % (owner, base)).lower()]))
        else:
            print('FAIL %-55s powers up %s, source initialiser says %s' % (name, got, want))
            failures += 1

    print('checks %d failures %d' % (checks, failures))
    return 0 if checks > 1 and failures == 0 else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
