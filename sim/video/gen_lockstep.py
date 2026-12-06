# SPDX-License-Identifier: GPL-3.0-or-later
"""Write a lockstep bench for one video block: rtl/video's entity (library work) against upstream's (library up).

usage: python gen_lockstep.py <vidcont|compositor|spritec> <repo root> <out.vhd>

Both instances get the same stimulus; every output of both is compared once per clock cycle, after the inputs of
that cycle have settled (so registered and combinational outputs are both checked). Stimulus per input class:
  config  held for an epoch (1..2 frames), then re-drawn: modes, priorities, enables, offsets, timing registers
  data    re-drawn every cycle
  lookup  a hash of upstream's outputs that address it, as the memory or palette behind the port would answer;
          the salt changes per epoch, so memory contents change between epochs
  timing  from a line/frame counter with an epoch-random line length and line count
  fixed   a constant (the value X68K_top ties)
One epoch in eight is "chaos": config and timing inputs are re-drawn every cycle. In the other epochs the
config inputs are re-drawn in one cycle in 5000, with the raster running. Random values are biased to
zero, all ones, small values and a per-epoch pool, so that equal priorities, transparent colours and equal
colours occur often. The bench prints "cycles C checks N mismatches M" and fails unless N > 0 and M = 0.
Outputs listed in a bench's 'delayed' are N ce later in rtl/video by design (vidcont's palette numbers, 1, and
line buffer write port, 2, registered for 80 MHz at C8): each is compared against upstream's value in the Nth
last earlier cycle with ce high, from the Nth such cycle on.
Inputs listed in 'own' are memories behind an output with the M10K's registered address: each instance gets its
own, a hash of the address it presented in the last earlier cycle with ce high (vid_ce is 1 in the core, where
this is the block RAM's address register).
Outputs listed in a bench's 'quasi' take part of their value from configuration inputs through a register in
rtl/video (vidcont's addry: the configuration term is registered on ce): each is compared only in cycles where
those inputs equal their values in the last earlier cycle with ce high, i.e. outside the clock after a
configuration change; the other cycles are counted as skipped.
"""
import re
import sys

BENCH = {
    'vidcont': dict(
        entity='vidcont', file='rtl/VIDEO/vidcont.vhd', generics={'arange': 24, 'ref_compositor': 'true'},
        clk='vidclk', ce=['vid_ce'], rst='rstn',
        fixed={'t_base': '"011100000000000000000000"', 'g_base': '"011101000000000000000000"'},
        data=[],
        lookup={**{f'g{p}{s}_rdat': (f'g{p}{s}_addr', 16 + 2 * p + s) for p in (0, 1) for s in range(4)},
                **{f't{t}_rdat{k}': (f't{t}_addr', 30 + 4 * t + k) for t in (0, 1) for k in range(4)},
                'sprite_in': ('addrx & addry', 40)},
        own={'tpalin': ('tpalno', 41), 'spalin': ('spalno', 42),
             'gpalin': ('gpal0no & gpal1no', 43), 'gpalin2': ('gpal0no2 & gpal1no2', 44),
             'gpalevenin': ('gpal0no & gpal1no', 45), 'gpalodd2in': ('gpal0no2 & gpal1no2', 46)},
        timing={'hcomp': 'b(hc = ll - 1)', 'vpstart': 'b(vc = vs and hc = 0)', 'hblank': 'b(hc >= hb)',
                'vblank': 'b(vc >= vb)', 'lsel': 'b(vc mod 2 = 1)', 'field': 'b(fld = 1)',
                'r09_wr_toggle': 'b(tg = 1)', 'gclrbgn': 'b(rnd(4000) = 0)', 'gclrend': 'b(rnd(4000) = 0)'},
        delayed={'lbaddr': 2, 'lbwdat': 2, 'lbwr': 2, 'tpalno': 1, 'spalno': 1,
                 'gpal0no': 1, 'gpal1no': 1, 'gpal0no2': 1, 'gpal1no2': 1},
        quasi={'addry': ['vvbgn', 'sp_vdisp', 'hres', 'vres', 'vd1', 'hfreq', 'sp_vres', 'sp_lh']}),
    'compositor': dict(
        entity='vc_compositor_normal', file='rtl/VIDEO/vc_compositor.vhd', generics={},
        clk=None, ce=[], rst=None, fixed={}, data='*', lookup={}, timing={}),
    'spritec': dict(
        entity='spritec', file='rtl/SPRITE/spritec.vhd', generics={},
        clk='clk', ce=['ce'], rst='rstn', fixed={}, data=[],
        lookup={'sprxpos': ('sprno', 1), 'sprypos': ('sprno', 2), 'sprVR': ('sprno', 3), 'sprHR': ('sprno', 4),
                'sprCOLOR': ('sprno', 5), 'sprPAT': ('sprno', 6), 'sprPRI': ('sprno', 7),
                'bgVR': ('bgaddr', 8), 'bgHR': ('bgaddr', 9), 'bgCOLOR': ('bgaddr', 10), 'bgPAT': ('bgaddr', 11),
                'dotin': ('patno & dotx & doty', 12)},
        timing={'hcomp': 'b(hc = ll - 1)', 'linenum': 'v(vc, 9)', 'rdaddr': 'v(hc, 9)'}),
}


def ports(src, generics):
    text = re.sub(r'--[^\n]*', '', src)
    m = re.search(r'\bentity\s+\w+\s+is(.*?)\bend\b', text, re.S | re.I)
    body = m.group(1)
    pm = re.search(r'\bport\s*\((.*)\)\s*;', body, re.S | re.I)
    out = []
    for decl in pm.group(1).split(';'):
        d = re.match(r'\s*([\w\s,]+?)\s*:\s*(in|out)\s+(std_logic_vector\s*\((.+?)\s+downto\s+(.+?)\)|std_logic)',
                     decl, re.S | re.I)
        if not d:
            continue
        w = 1 if d.group(4) is None else eval(d.group(4), {}, dict(generics)) - eval(d.group(5), {}, dict(generics)) + 1
        for n in d.group(1).split(','):
            out.append((n.strip(), d.group(2).lower(), None if d.group(4) is None else w))
    return out


def main(which, root, dst):
    b = BENCH[which]
    pl = ports(open(f'{root}/upstream/X68000_MiSTer/{b["file"]}', encoding='latin-1').read(),
               {k: v for k, v in b['generics'].items() if isinstance(v, int)})
    ins = [p for p in pl if p[1] == 'in']
    outs = [p for p in pl if p[1] == 'out']
    own = b.get('own', {})
    special = {b['clk'], b['rst'], *b['ce'], *b['fixed'], *b['lookup'], *b['timing'], *own}
    if b['data'] == '*':
        data = [p for p in ins if p[0] not in special]
        config = []
    else:
        data = [p for p in ins if p[0] in b['data']]
        config = [p for p in ins if p[0] not in special and p[0] not in b['data']]
    w = {p[0]: p[2] for p in pl}
    ty = lambda n: 'std_logic' if w[n] is None else f'std_logic_vector({w[n] - 1} downto 0)'
    gen = ', '.join(f'{k} => {v}' for k, v in b['generics'].items())
    gmap = f' generic map({gen})' if gen else ''
    L = []
    a = L.append
    a('-- Generated by sim/video/gen_lockstep.py; do not edit.')
    a('library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; library up;')
    a(f'entity tb_{which} is generic(SEED :integer := 1; CYCLES :integer := 1000000); end;')
    a(f'architecture sim of tb_{which} is')
    a("signal clk_tb :std_logic := '0';")
    a('signal done :boolean := false;')
    for n, d, _ in ins:
        if n in own:
            a(f'signal i_n_{n}, i_u_{n} :{ty(n)};')
        elif n != b['clk']:
            a(f'signal i_{n} :{ty(n)};')
    for n, d, _ in outs:
        a(f'signal n_{n}, u_{n} :{ty(n)};')
    a('begin')
    a('clk_tb <= not clk_tb after 5 ns when not done;')
    for lib, pre in (('work', 'n'), ('up', 'u')):
        pm = []
        for n, d, _ in pl:
            if d == 'in':
                pm.append(f'{n} => ' + ('clk_tb' if n == b['clk'] else f'i_{pre}_{n}' if n in own else f'i_{n}'))
            else:
                pm.append(f'{n} => {pre}_{n}')
        a(f'{"dut" if pre == "n" else "ref"}: entity {lib}.{b["entity"]}{gmap} port map(' + ', '.join(pm) + ');')
    a('process')
    a("  variable s :unsigned(31 downto 0) := unsigned'(x\"9E3779B9\") xor to_unsigned(SEED, 32);")
    a('  -- the check count is chk_m millions plus chk: an INTEGER overflows past 2**31 checks')
    a('  variable chk, chk_m, bad, ep, hc, ll, vc, nl, hb, vb, vs, fld, tg, eleft :integer := 0;')
    a('  variable chaos :boolean := false;')
    dl = b.get('delayed', {})
    for n, k in dl.items():
        for j in range(1, k + 1):
            a(f'  variable h{j}_{n} :{ty(n)};')
    a('  variable hv :integer := 0;')
    a('  variable epce, eskip :integer := 0;  -- ce cycles since the epoch began; compares skipped after it')
    ow = lambda src: sum(w[t.strip()] or 1 for t in src.split('&'))
    for n, (src, salt) in own.items():
        a(f'  variable pa_n_{n}, pa_u_{n} :std_logic_vector({ow(src) - 1} downto 0) := (others => \'0\');')
    qs = b.get('quasi', {})
    qin = sorted({i for v in qs.values() for i in v})
    for n in qin:
        a(f'  variable q_{n} :{ty(n)};')
    a('  variable qv :boolean := false;')
    a('  variable skip :integer := 0;')
    a('  type pool_t is array(0 to 3) of unsigned(31 downto 0);')
    a('  variable pool :pool_t;')
    a('  impure function rnd(n :integer) return integer is begin')
    a('    s := s xor shift_left(s, 13); s := s xor shift_right(s, 17); s := s xor shift_left(s, 5);')
    a('    return to_integer(s(30 downto 0)) mod n; end function;')
    a('  impure function rv(wd :integer) return std_logic_vector is')
    a('    variable r :std_logic_vector(wd - 1 downto 0); begin')
    a("    for i in 0 to wd - 1 loop if rnd(2) = 1 then r(i) := '1'; else r(i) := '0'; end if; end loop; return r; end function;")
    a('  -- biased: zero, all ones, small, per-epoch pool, else uniform')
    a('  impure function bv(wd :integer) return std_logic_vector is')
    a('    variable r :std_logic_vector(wd - 1 downto 0); variable k :integer := rnd(20); begin')
    a("    if k < 4 then r := (others => '0'); elsif k < 6 then r := (others => '1');")
    a('    elsif k < 8 then r := std_logic_vector(to_unsigned(rnd(4), wd));')
    a('    elsif k < 11 then r := std_logic_vector(resize(pool(rnd(4)), wd)); else r := rv(wd); end if;')
    a('    return r; end function;')
    a('  impure function bb return std_logic is begin if rnd(2) = 0 then return \'1\'; else return \'0\'; end if; end function;')
    a("  function b(c :boolean) return std_logic is begin if c then return '1'; else return '0'; end if; end function;")
    a('  function v(x, wd :integer) return std_logic_vector is begin return std_logic_vector(to_unsigned(x mod 2**wd, wd)); end function;')
    a('  -- the memory or palette behind an input: a hash of the address and the epoch salt, zero a quarter of the time')
    a('  function hsh(x :std_logic_vector; salt, wd :integer) return std_logic_vector is')
    a('    variable h :unsigned(31 downto 0) := to_unsigned(salt mod 2**30, 32) xor x"9E3779B9"; begin')
    a('    for i in 0 to x\'length - 1 loop')
    a("      if x(x'low + i) = '1' then h := h xor rotate_left(to_unsigned(16#45D9F3B#, 32), i); end if;")
    a('      h := rotate_left(h, 5) + to_unsigned(16#27D4EB2D#, 32); end loop;')
    a('    h := h xor shift_right(h, 15); h := resize(h * to_unsigned(16#2C1B3C6D#, 32), 32); h := h xor shift_right(h, 12);')
    a('    if h(31 downto 30) = "00" then h := (others => \'0\'); end if;')
    a('    return std_logic_vector(resize(h, wd)); end function;')
    a('begin')
    if b['rst']:
        a(f"  i_{b['rst']} <= '0';")
    for n, v in b['fixed'].items():
        a(f'  i_{n} <= {v};')
    a('  for cyc in 0 to CYCLES - 1 loop')
    a('    if eleft = 0 then')
    a('      ep := ep + 1; chaos := rnd(8) = 0; epce := 0;')
    a('      for i in 0 to 3 loop pool(i) := unsigned(rv(32)); end loop;')
    a('      if rnd(4) = 0 then ll := 300 + rnd(1200); else ll := 48 + rnd(150); end if;')
    a('      if rnd(8) = 0 then nl := 300 + rnd(800); else nl := 8 + rnd(112); end if;')
    a('      hb := ll * 3 / 4; vb := nl - 1 - rnd(1 + nl / 4); vs := rnd(1 + nl / 8);')
    a('      eleft := ll * nl * (1 + rnd(2)); hc := 0; vc := 0;')
    for n, d, wd in config:
        a(f'      i_{n} <= ' + ('bb;' if wd is None else f'bv({wd});'))
    a('    end if;')
    a('    eleft := eleft - 1;')
    a('    hc := hc + 1; if hc = ll then hc := 0; vc := vc + 1; if vc = nl then vc := 0; fld := 1 - fld; end if; end if;')
    a('    if rnd(5000) = 0 then tg := 1 - tg; end if;')
    a('    if chaos then')
    for n, d, wd in config:
        a(f'      i_{n} <= ' + ('bb;' if wd is None else f'bv({wd});'))
    for n in b['timing']:
        a(f'      i_{n} <= ' + ('bb;' if w[n] is None else f'bv({w[n]});'))
    a('    else')
    for n, e in b['timing'].items():
        a(f'      i_{n} <= {e};')
    if config:
        # a configuration change in the middle of a normal epoch, with the raster running: one in 5000 cycles
        a('      if rnd(5000) = 0 then')
        for n, d, wd in config:
            a(f'        i_{n} <= ' + ('bb;' if wd is None else f'bv({wd});'))
        a('      end if;')
    a('    end if;')
    for n, d, wd in data:
        a(f'    i_{n} <= ' + ('bb;' if wd is None else f'bv({wd});'))
    for n in b['ce']:
        a(f"    i_{n} <= b(rnd(8) /= 0);")
    if b['rst']:
        a(f"    if cyc > 16 then i_{b['rst']} <= b(rnd(200000) /= 0); end if;")
    for n, (src, salt) in b['lookup'].items():
        expr = ' & '.join(f'u_{t.strip()}' for t in src.split('&'))
        r = f'hsh({expr}, ep * 64 + {salt}, {w[n] or 1})'
        a(f'    i_{n} <= ' + (f'{r}(0);' if w[n] is None else f'{r};'))
    for n, (src, salt) in own.items():
        for pre in ('n', 'u'):
            r = f'hsh(pa_{pre}_{n}, ep * 64 + {salt}, {w[n] or 1})'
            a(f'    i_{pre}_{n} <= ' + (f'{r}(0);' if w[n] is None else f'{r};'))
    a('    wait for 3 ns;')
    for n, d, wd in outs:
        ref = f'h{dl[n]}_{n}' if n in dl else f'u_{n}'
        if n in qs:
            a('    if qv and ' + ' and '.join(f'i_{i} = q_{i}' for i in qs[n]) + ' then')
        else:
            # 'own' memories change contents at an epoch's start; an instance one ce behind meets the new
            # contents one ce earlier in its pipeline, so the delayed outputs settle for their depth + 1 ce
            a(f'    if hv >= {dl[n]} and (epce > {dl[n]} or {str(not own).lower()}) then' if n in dl else '    if true then')
        a(f'    chk := chk + 1; if chk = 1000000 then chk := 0; chk_m := chk_m + 1; end if;')
        a(f'    if n_{n} /= {ref} then bad := bad + 1; if bad <= 20 then')
        a(f'      report "mismatch {n} at cycle " & integer\'image(cyc) severity warning; end if; end if;')
        a('    end if;')
    for n in qs:
        a('    if not (qv and ' + ' and '.join(f'i_{i} = q_{i}' for i in qs[n]) + ') then skip := skip + 1; end if;')
    if qin:
        a(f"    if i_{b['ce'][0]} = '1' then qv := true;")
        for n in qin:
            a(f'      q_{n} := i_{n};')
        a('    end if;')
    if dl or own:
        for n in dl:
            a(f'    if hv >= {dl[n]} and not (epce > {dl[n]} or {str(not own).lower()}) then eskip := eskip + 1; end if;')
        a(f"    if i_{b['ce'][0]} = '1' then hv := hv + 1; epce := epce + 1;")
        for n, k in dl.items():
            for j in range(k, 1, -1):
                a(f'      h{j}_{n} := h{j - 1}_{n};')
            a(f'      h1_{n} := u_{n};')
        for n, (src, salt) in own.items():
            for pre in ('n', 'u'):
                a(f'      pa_{pre}_{n} := ' + ' & '.join(f'{pre}_{t.strip()}' for t in src.split('&')) + ';')
        a('    end if;')
    a('    wait until rising_edge(clk_tb); wait for 1 ns;')
    a('  end loop;')
    a('  report "quasi-static compares skipped " & integer\'image(skip) & ", epoch-start compares skipped " & integer\'image(eskip) severity note;')
    a('  if chk_m = 0 then')
    a('    report "cycles " & integer\'image(CYCLES) & " checks " & integer\'image(chk) & " mismatches " & integer\'image(bad) severity note;')
    a('  else')
    a('    report "cycles " & integer\'image(CYCLES) & " checks " & integer\'image(chk_m) & integer\'image(1000000 + chk)(2 to 7) & " mismatches " & integer\'image(bad) severity note;')
    a('  end if;')
    a('  assert bad = 0 and (chk > 0 or chk_m > 0) report "FAIL" severity failure;')
    a('  done <= true; wait;')
    a('end process;')
    a('end sim;')
    open(dst, 'w', newline='\n').write('\n'.join(L) + '\n')


if __name__ == '__main__':
    main(*sys.argv[1:4])
