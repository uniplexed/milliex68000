# SPDX-License-Identifier: GPL-3.0-or-later
"""Exhaustive check of X68K_top's image-bus steering (fdu_sel), taken verbatim from rtl/top/X68K_top.vhd.

fdu_sel picks mist_lba and mist_buffdin from fdu (slots 1..0) or diskemu (slots 7..2). Both engines drop their
request when their ack rises and the host moves the sector's bytes under the ack, so the ack must decide:
  an ack on 1..0 -> fdu; an ack on 7..2 -> diskemu, whatever fdu requests; no ack -> fdu if it requests.
The script copies the fdu_sel assignment into a small NVC bench, drives every combination of fdu's mist_rd/wr
(4 bits) and mist_ack (8 bits), and prints "checks N errors E"; PASS only if N > 0 and E = 0.
usage: python sim/top/check_steering.py
"""
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent.parent
NVC = ROOT / 'tools' / 'nvc' / 'PFiles' / 'NVC' / 'bin' / 'nvc.exe'
WORK = ROOT / 'build' / 'sim' / 'top'

src = (ROOT / 'rtl' / 'top' / 'X68K_top.vhd').read_text(encoding='latin-1')
m = re.search(r'^\s*(fdu_sel\s*<=.*?;)', src, re.M | re.S)
if not m:
    sys.exit('FAIL: no fdu_sel assignment in X68K_top.vhd')
expr = re.sub(r'--[^\n]*', '', m.group(1))

bench = f'''library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity tb_steering is end;
architecture sim of tb_steering is
signal fdu_mist_rd, fdu_mist_wr :std_logic_vector(1 downto 0);
signal mist_ack :std_logic_vector(7 downto 0);
signal fdu_sel :std_logic;
begin
{expr}
process
  variable checks, errors :integer := 0;
  variable want :std_logic;
  variable v :unsigned(11 downto 0);
begin
  for i in 0 to 4095 loop
    v := to_unsigned(i, 12);
    fdu_mist_rd <= std_logic_vector(v(1 downto 0)); fdu_mist_wr <= std_logic_vector(v(3 downto 2));
    mist_ack <= std_logic_vector(v(11 downto 4));
    wait for 1 ns;
    if mist_ack(1 downto 0) /= "00" then want := '1';
    elsif mist_ack(7 downto 2) /= "000000" then want := '0';
    elsif (fdu_mist_rd or fdu_mist_wr) /= "00" then want := '1';
    else want := '0'; end if;
    checks := checks + 1;
    if fdu_sel /= want then
      errors := errors + 1;
      if errors <= 5 then
        report "rd/wr " & to_string(fdu_mist_rd) & "/" & to_string(fdu_mist_wr) & " ack " & to_string(mist_ack) &
               ": fdu_sel " & std_logic'image(fdu_sel) & ", want " & std_logic'image(want) severity warning;
      end if;
    end if;
  end loop;
  report "checks " & integer'image(checks) & " errors " & integer'image(errors) severity note;
  wait;
end process;
end sim;
'''
WORK.mkdir(parents=True, exist_ok=True)
(WORK / 'tb_steering.vhd').write_text(bench)
r = subprocess.run([str(NVC), '--std=2008', '--work=work:work', '-a', 'tb_steering.vhd', '-e', '--jit', 'tb_steering',
                    '-r'], cwd=WORK, capture_output=True, text=True)
out = r.stdout + r.stderr
print('\n'.join(l for l in out.splitlines() if 'checks' in l or 'want' in l or 'Error' in l))
s = re.search(r'checks (\d+) errors (\d+)', out)
ok = r.returncode == 0 and s and int(s.group(1)) > 0 and int(s.group(2)) == 0
print('PASS' if ok else 'FAIL')
sys.exit(0 if ok else 1)
