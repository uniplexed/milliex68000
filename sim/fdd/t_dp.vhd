-- SPDX-License-Identifier: GPL-3.0-or-later
-- sim_dpssram check: a port-1 write shows on port 2's output (sh: nvc -e t_dp -r).
library ieee; use ieee.std_logic_1164.all; use ieee.std_logic_unsigned.all;
entity t_dp is end;
architecture s of t_dp is
signal clk:std_logic:='0'; signal a1,a2:std_logic_vector(8 downto 0):=(others=>'0');
signal w1,d1,q1,q2:std_logic_vector(7 downto 0):=(others=>'0'); signal we:std_logic:='0';
begin
clk<=not clk after 5 ns;
u: entity work.dpssram generic map(9,8) port map(a1,d1,we,q1,a2,x"00",'0',q2,clk);
process begin
 wait until rising_edge(clk); a1<="000000101"; d1<=x"5a"; we<='1'; a2<="000000101";
 wait until rising_edge(clk); we<='0';
 wait until rising_edge(clk); wait until rising_edge(clk);
 report "q2=" & integer'image(conv_integer(q2)) & " q1=" & integer'image(conv_integer(q1));
 wait;
end process;
end;
