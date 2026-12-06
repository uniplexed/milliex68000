-- SPDX-License-Identifier: GPL-3.0-or-later
-- Directed check: 256-colour mode, two pages on, special priority on (EXON=1, H/P=0, B/P=1), TwinBee's play mode
-- registers. The first-priority page holds a non-zero code whose palette colour is black, the second page a
-- non-zero code with a visible colour. Reports what the line buffer gets inside the display window.
-- usage: see run_g8_black.sh. Works on rtl/video/vidcont.vhd and on upstream's (dbg_src is left open).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_g8_black is
	generic (VRAM :std_logic_vector(15 downto 0) := x"4402";   -- page 0 code 02, page 1 code 44
	         EXON :std_logic := '1');
end entity;

architecture sim of tb_g8_black is
	signal clk :std_logic := '0';
	signal rstn, hcomp, vpstart :std_logic := '0';
	signal lbwdat, gpalin, gpalin2, gpaleven, gpalodd2 :std_logic_vector(15 downto 0);
	signal lbaddr :std_logic_vector(9 downto 0);
	signal lbwr :std_logic;
	signal p0, p1, p02, p12 :std_logic_vector(7 downto 0);
	signal done :boolean := false;
	-- graphic palette: codes 00 and 02 black, 44 a visible colour, the rest another
	function pal(n :std_logic_vector(7 downto 0)) return std_logic_vector is
	begin
		if n = x"00" or n = x"02" then return x"0000";
		elsif n = x"44" or n = x"45" then return x"F800";
		else return x"07C0"; end if;
	end function;
begin
	clk <= not clk after 5 ns when not done;
	process(clk) begin
		if rising_edge(clk) then
			gpalin <= pal(p0); gpalin2 <= pal(p02);
			gpaleven <= pal(p0(7 downto 1) & '0'); gpalodd2 <= pal(p02(7 downto 1) & '1');
		end if;
	end process;

	dut : entity work.vidcont generic map (arange => 22, ref_compositor => true) port map (
		t_base => (others => '0'), g_base => (others => '0'),
		g00_rdat => VRAM, g01_rdat => VRAM, g02_rdat => VRAM, g03_rdat => VRAM,
		g10_rdat => VRAM, g11_rdat => VRAM, g12_rdat => VRAM, g13_rdat => VRAM,
		t0_rdat0 => x"0000", t0_rdat1 => x"0000", t0_rdat2 => x"0000", t0_rdat3 => x"0000",
		t1_rdat0 => x"0000", t1_rdat1 => x"0000", t1_rdat2 => x"0000", t1_rdat3 => x"0000",
		t_hoffset => (others => '0'), t_voffset => (others => '0'),
		g0_hoffset => (others => '0'), g0_voffset => (others => '0'),
		g1_hoffset => (others => '0'), g1_voffset => (others => '0'),
		g2_hoffset => (others => '0'), g2_voffset => (others => '0'),
		g3_hoffset => (others => '0'), g3_voffset => (others => '0'),
		gmode => "01", memres => '0', hres => "00", vres => '0', vd1 => '0', field => '0',
		sp_vres => '0', sp_lh => '0', txten => '1', grpen => '1', spren => '1',
		graphen => "11111", grpri => x"E4", pri_sp => "01", pri_tx => "00", pri_gr => "10",
		exon => EXON, hp => '0', bp => '1', gg => '0', gt => '0', ah => '0', ys => '0', vht => '0', lsel => '0',
		lbaddr => lbaddr, lbwdat => lbwdat, lbwr => lbwr,
		hcomp => hcomp, vpstart => vpstart, hrl => '0', hfreq => '0',
		htotal => x"25", hvbgn => x"00", hvend => x"20",
		vtotal => "0100000011", vvbgn => "0000010000", vvend => "0100000000",
		sp_hdisp => "000100", sp_vdisp => x"10", sprite_in => x"00",
		tpalin => x"0000", tpal0in => x"0000", gpal0in => x"0000", spalin => x"0000",
		gpal0no => p0, gpal1no => p1, gpalin => gpalin, gpal0no2 => p02, gpal1no2 => p12, gpalin2 => gpalin2,
		gpalevenin => gpaleven, gpalodd2in => gpalodd2,
		rintline => (others => '0'), gclrbgn => '0', gclrend => '0', gclrpage => "0000",
		hblank => '0', vblank => '0', vidclk => clk, vid_ce => '1', rstn => rstn);

	process
		variable n, black, page1, other :natural := 0;
	begin
		wait for 100 ns; wait until rising_edge(clk); rstn <= '1';
		wait until rising_edge(clk); vpstart <= '1'; wait until rising_edge(clk); vpstart <= '0';
		for line in 0 to 5 loop
			for i in 0 to 399 loop
				wait until rising_edge(clk);
				-- lines 3 on: past the line caches' start-up; addresses 16..239: inside the 256-dot window
				if line >= 3 and lbwr = '1' and unsigned(lbaddr) >= 16 and unsigned(lbaddr) < 240 then
					n := n + 1;
					if lbwdat = x"0000" then black := black + 1;
					elsif lbwdat = x"F800" then page1 := page1 + 1;
					else other := other + 1; end if;
				end if;
			end loop;
			hcomp <= '1'; wait until rising_edge(clk); hcomp <= '0';
		end loop;
		report "checks " & natural'image(n) & " black " & natural'image(black) &
		       " second_page " & natural'image(page1) & " other " & natural'image(other);
		done <= true; wait;
	end process;
end architecture;
