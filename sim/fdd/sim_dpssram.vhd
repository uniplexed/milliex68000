-- SPDX-License-Identifier: GPL-3.0-or-later
-- Simulation model of upstream LIB/dpssram (altsyncram BIDIR_DUAL_PORT, registered address,
-- unregistered output): an M10K reads its registered address every clock, so a write on the
-- other port shows on q. The altera_mf behavioural model did not show that in NVC.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
entity dpssram is
generic(awidth :integer :=8; dwidth :integer :=8);
port(
	addr1 :in std_logic_vector(awidth-1 downto 0); wdat1 :in std_logic_vector(dwidth-1 downto 0);
	wr1 :in std_logic; rdat1 :out std_logic_vector(dwidth-1 downto 0);
	addr2 :in std_logic_vector(awidth-1 downto 0); wdat2 :in std_logic_vector(dwidth-1 downto 0);
	wr2 :in std_logic; rdat2 :out std_logic_vector(dwidth-1 downto 0);
	clk :in std_logic);
end dpssram;
architecture sim of dpssram is
type mem_t is array(0 to 2**awidth-1) of std_logic_vector(dwidth-1 downto 0);
signal mem :mem_t := (others=>(others=>'0'));
signal a1, a2 :std_logic_vector(awidth-1 downto 0) := (others=>'0');
begin
	process(clk) begin
		if rising_edge(clk) then
			a1<=addr1; a2<=addr2;
			if wr1='1' then mem(conv_integer(addr1))<=wdat1; end if;
			if wr2='1' then mem(conv_integer(addr2))<=wdat2; end if;
		end if;
	end process;
	rdat1<=mem(conv_integer(a1));
	rdat2<=mem(conv_integer(a2));
end sim;
