-- SPDX-License-Identifier: GPL-3.0-or-later
-- Lockstep of rtl/rtc/rp5c15.vhd (16 Hz alarm from a down-counter) against upstream's rp5c15 (library up):
-- the same random register writes, clock enables, RTCIN loads and resets drive both; every cycle the read
-- data of a random register, alarm and clkout must match. Prints "checks N mismatches M"; fails on M > 0.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library up;

entity tb_rp5c15_lockstep is
generic(
	CLKFREQ	:integer	:=10000;	-- small, so seconds and 16 Hz periods pass quickly
	CYCLES	:integer	:=2000000;
	SEED	:integer	:=1
);
end tb_rp5c15_lockstep;

architecture sim of tb_rp5c15_lockstep is
signal	clk		:std_logic	:='0';
signal	ce, wr, rstn	:std_logic	:='0';
signal	addr, wdat	:std_logic_vector(3 downto 0)	:=(others=>'0');
signal	rtcin	:std_logic_vector(64 downto 0)	:=(others=>'0');
signal	rd_new, rd_up	:std_logic_vector(3 downto 0);
signal	al_new, al_up, co_new, co_up	:std_logic;
signal	done	:boolean	:=false;
begin
	clk<=not clk after 5 ns when not done;

	dut: entity work.rp5c15 generic map(CLKFREQ, x"20") port map(
		addr=>addr, wdat=>wdat, rdat=>rd_new, wr=>wr, clkout=>co_new, alarm=>al_new,
		RTCIN=>rtcin, clk=>clk, ce=>ce, rstn=>rstn);
	ref: entity up.rp5c15 generic map(CLKFREQ, x"20") port map(
		addr=>addr, wdat=>wdat, rdat=>rd_up, wr=>wr, clkout=>co_up, alarm=>al_up,
		RTCIN=>rtcin, clk=>clk, ce=>ce, rstn=>rstn);

	process
	variable s	:unsigned(31 downto 0)	:=unsigned'(x"9E3779B9") xor to_unsigned(SEED, 32);
	variable r	:integer;
	variable checks, bad	:integer	:=0;
	impure function rnd(n :integer) return integer is
	begin
		-- xorshift32
		s:=s xor shift_left(s, 13); s:=s xor shift_right(s, 17); s:=s xor shift_left(s, 5);
		return to_integer(s(30 downto 0)) mod n;
	end function;
	begin
		rstn<='0';
		for i in 0 to 9 loop wait until rising_edge(clk); end loop;
		rstn<='1';
		for i in 0 to CYCLES-1 loop
			wait until falling_edge(clk);
			ce<='1' when rnd(4)/=0 else '0';
			addr<=std_logic_vector(to_unsigned(rnd(16), 4));
			wr<='0';
			r:=rnd(1000);
			if(r<8)then
				-- register write; mostly the control registers (13..15: bank, test, reset incl. alarm masks)
				if(rnd(2)=0)then addr<=std_logic_vector(to_unsigned(13+rnd(3), 4)); end if;
				wdat<=std_logic_vector(to_unsigned(rnd(16), 4));
				wr<='1';
			elsif(r=8)then
				rtcin<=std_logic_vector(to_unsigned(rnd(2), 1)) & x"00" &
					std_logic_vector(to_unsigned(rnd(2**30), 32)) & std_logic_vector(to_unsigned(rnd(2**24), 24));
			elsif(r=9 and rnd(200)=0)then
				rstn<='0';
			else
				rstn<='1';
			end if;
			wait until rising_edge(clk);
			wait for 1 ns;
			checks:=checks+1;
			if(rd_new/=rd_up or al_new/=al_up or co_new/=co_up)then
				bad:=bad+1;
				if(bad<=10)then
					report "mismatch at cycle " & integer'image(i) & " addr " & integer'image(to_integer(unsigned(addr)))
						severity warning;
				end if;
			end if;
		end loop;
		report "checks " & integer'image(checks) & " mismatches " & integer'image(bad) severity note;
		assert bad=0 and checks>0 report "FAIL" severity failure;
		done<=true;
		wait;
	end process;
end sim;
