-- SPDX-License-Identifier: GPL-3.0-or-later
-- rastercopy against a model of the memory side's request protocol (rtl/mem/tv_burst.sv): a request is the
-- one-clock `cpy` pulse; the memory takes it only if it is not already on a block (a pulse during a block is lost),
-- works for 20..120 clocks, and toggles `ack`. A copy is 8 blocks (selwidth 3) the program may stop at any clock and
-- start again at once. Random start/stop; run with upstream's rastercopy (fails) and rtl/video's (passes).
-- Checks: no request is lost; the blocks the memory takes run 0,1,2.. within each copy (a new copy starts at 0, never
-- skips a block); a start in the clock of a stop, with the copy idle, starts nothing (stop wins, as upstream's
-- override of the state; upstream still pulsed `cpy`, with the plane cleared).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_rcpy is
generic(SEED :integer := 1; CLOCKS :integer := 3000000; PSTOP :real := 0.004; PSTART :real := 0.01);
end tb_rcpy;

architecture sim of tb_rcpy is
signal clk, rstn, start, stop, busy, cpy, ack, ce :std_logic := '0';
signal plane, cplane :std_logic_vector(3 downto 0) := (others=>'0');
signal srcaddr, dstaddr :std_logic_vector(13 downto 0);
signal done :boolean := false;
begin
	rstn <= '0', '1' after 100 ns;
	ce <= '1';
	clk <= not clk after 5 ns when not done;

	dut : entity work.rastercopy
		generic map(arange=>14, brsize=>7)
		port map(src=>x"10", dst=>x"20", plane=>plane, start=>start, stop=>stop, busy=>busy,
			t_base=>(others=>'0'), srcaddr=>srcaddr, dstaddr=>dstaddr, cplane=>cplane, cpy=>cpy, ack=>ack,
			clk=>clk, ce=>ce, rstn=>rstn);

	-- the memory side
	mem : process(clk)
		variable kgo :boolean := false;
		variable cnt :integer := 0;
		variable capsel, prev :integer := -1;
		variable s1, s2 :integer := SEED;
		variable r :real;
		variable lost, jumps, blocks, stopwin :integer := 0;
		variable ps, pp, pb :std_logic := '0';
	begin
		if rising_edge(clk) and rstn = '1' then
			if cpy = '1' then
				if not kgo then
					kgo := true;
					uniform(s1, s2, r); cnt := 20 + integer(r * 100.0);
					capsel := to_integer(unsigned(srcaddr(2 downto 0)));
					if capsel /= 0 and capsel /= prev + 1 then jumps := jumps + 1; report "block " & integer'image(capsel) & " after " & integer'image(prev) severity warning; end if;
					prev := capsel; blocks := blocks + 1;
				else
					lost := lost + 1;
				end if;
			end if;
			if kgo then
				cnt := cnt - 1;
				if cnt = 0 then kgo := false; ack <= not ack; end if;
			end if;
			if ps = '1' and pp = '1' and pb = '0' and cpy = '1' then stopwin := stopwin + 1; end if;
			if cpy = '1' and cplane = x"0" then stopwin := stopwin + 1; end if;
			ps := start; pp := stop; pb := busy;
		end if;
		if now > (CLOCKS * 10) * 1 ns and not done then
			report "blocks " & integer'image(blocks) & " lost requests " & integer'image(lost) & " block order violations " & integer'image(jumps) & " stop-wins violations " & integer'image(stopwin);
			if blocks < 1000 then report "FAIL too few blocks" severity failure; end if;
			if lost /= 0 or jumps /= 0 or stopwin /= 0 then report "FAIL" severity failure; else report "PASS"; end if;
			done <= true;
		end if;
	end process;

	-- the program: random start (plane mostly nonzero) and stop pulses, sometimes in the same clock
	stim : process(clk)
		variable s1, s2 :integer := SEED + 7;
		variable r :real;
		variable hold :integer := 0;
	begin
		if rising_edge(clk) then
			start <= '0'; stop <= '0';
			uniform(s1, s2, r);
			if r < PSTART then
				start <= '1';
				uniform(s1, s2, r);
				if r < 0.9 then plane <= x"F"; else plane <= x"0"; end if;
			end if;
			uniform(s1, s2, r);
			if r < PSTOP then stop <= '1'; end if;
		end if;
	end process;
end sim;
