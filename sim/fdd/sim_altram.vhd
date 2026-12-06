-- SPDX-License-Identifier: GPL-3.0-or-later
-- Simulation models of upstream diskemu/fecbuf and diskemu/sectram (altsyncram BIDIR_DUAL_PORT,
-- registered addresses, unregistered outputs), written as sim_dpssram.vhd: an M10K reads its
-- registered address every clock, so a write on either port shows on both outputs.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
ENTITY fecbuf IS
PORT(
	address_a, address_b	:in std_logic_vector(7 downto 0);
	clock_a	:in std_logic := '1';
	clock_b	:in std_logic;
	data_a, data_b	:in std_logic_vector(15 downto 0);
	wren_a, wren_b	:in std_logic := '0';
	q_a, q_b	:out std_logic_vector(15 downto 0)
);
END fecbuf;
architecture sim of fecbuf is
type mem_t is array(0 to 255) of std_logic_vector(15 downto 0);
signal mem :mem_t := (others=>(others=>'0'));
signal a1, a2 :std_logic_vector(7 downto 0) := (others=>'0');
begin
	-- ponytail: one process on clock_a; both clocks are the same clock in the X68000 top
	process(clock_a) begin
		if rising_edge(clock_a) then
			a1<=address_a; a2<=address_b;
			if wren_a='1' then mem(conv_integer(address_a))<=data_a; end if;
			if wren_b='1' then mem(conv_integer(address_b))<=data_b; end if;
		end if;
	end process;
	q_a<=mem(conv_integer(a1));
	q_b<=mem(conv_integer(a2));
end sim;

LIBRARY ieee;
USE ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
ENTITY sectram IS
PORT(
	address_a, address_b	:in std_logic_vector(8 downto 0);
	clock	:in std_logic := '1';
	data_a, data_b	:in std_logic_vector(7 downto 0);
	wren_a, wren_b	:in std_logic := '0';
	q_a, q_b	:out std_logic_vector(7 downto 0)
);
END sectram;
architecture sim of sectram is
type mem_t is array(0 to 511) of std_logic_vector(7 downto 0);
signal mem :mem_t := (others=>(others=>'0'));
signal a1, a2 :std_logic_vector(8 downto 0) := (others=>'0');
begin
	process(clock) begin
		if rising_edge(clock) then
			a1<=address_a; a2<=address_b;
			if wren_a='1' then mem(conv_integer(address_a))<=data_a; end if;
			if wren_b='1' then mem(conv_integer(address_b))<=data_b; end if;
		end if;
	end process;
	q_a<=mem(conv_integer(a1));
	q_b<=mem(conv_integer(a2));
end sim;
