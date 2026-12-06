-- SPDX-License-Identifier: GPL-3.0-or-later
-- Lockstep testbench: upstream DMA63450 (renamed DMA63450_orig) against the
-- shared-engine DMA63450. Both get identical inputs every clock; every output
-- port is compared every clock. The system model (CPU, memory, DTACK, DRQ)
-- follows the outputs of the upstream copy.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.textio.all;

entity tb_lockstep is
generic(
	SEED	:integer := 1;
	NCYC	:integer := 1000000;
	-- 0: ce high, with random low stretches; 1: ce one clock in four, as x68000_pocket's sys_ce (&div_sys)
	CEMODE	:integer := 0
);
end tb_lockstep;

architecture sim of tb_lockstep is
constant TCLK	:time := 10 ns;
constant NIN	:integer := 58;
constant NOUT	:integer := 71;

signal	clk		:std_logic := '0';
signal	cyc		:integer := 0;
signal	done	:boolean := false;

-- DUT inputs
signal	addrin	:std_logic_vector(23 downto 0);
signal	m_as	:std_logic := '1';
signal	b_rd	:std_logic;
signal	b_wr	:std_logic_vector(1 downto 0);
signal	b_din	:std_logic_vector(15 downto 0);
signal	b_ack	:std_logic := '1';
signal	drq		:std_logic_vector(3 downto 0) := "0000";
signal	pcli	:std_logic_vector(3 downto 0) := "1111";
signal	donei	:std_logic := '0';
signal	iack	:std_logic := '0';
signal	ce		:std_logic := '1';
signal	rstn	:std_logic := '0';
signal	scsi	:std_logic := '0';

-- CPU model drives these; addrin/b_rd/b_wr/b_din are muxed with the DMA
signal	cpu_addr	:std_logic_vector(23 downto 0) := (others=>'0');
signal	cpu_rd		:std_logic := '0';
signal	cpu_wr		:std_logic_vector(1 downto 0) := "00";
signal	cpu_wdat	:std_logic_vector(15 downto 0) := (others=>'0');
signal	cpu_rstn	:std_logic := '0';
signal	wd_rst		:std_logic := '0';
signal	mem_rdat	:std_logic_vector(15 downto 0) := (others=>'0');

type outs_t is record
	b_addr	:std_logic_vector(23 downto 0);
	b_as,b_rwn,b_uds,b_lds,b_doe,b_conte	:std_logic;
	b_dout	:std_logic_vector(15 downto 0);
	dack,pclo,doneo	:std_logic_vector(3 downto 0);
	d_rd,d_wr,dtc,int,sab	:std_logic;
	ivect	:std_logic_vector(7 downto 0);
end record;
signal	A,B,C	:outs_t;
-- C: rtl/dma again, clocked only on the edges where B's ce (or reset) acts, its inputs held from the falling
-- edge before. Equal outputs at every rising edge show that no register of rtl/dma moves without ce outside
-- reset: the ground for a DMA-to-DMA multicycle in pocket.sdc (sys_ce is one sysclk in four in the core).
signal	cclk, cen	:std_logic := '0';
signal	invc	:std_logic_vector(NIN-1 downto 0);
signal	ovc		:std_logic_vector(NOUT-1 downto 0);
shared variable n_cecmp, n_ceoff	:natural := 0;
-- AS released on an edge where ce is low and still high at the next ce edge, with DRQ up on some channel: the case
-- where DMA63450's lm_as must hold its old value across ce-low edges for buschkv(4) to fire on the ce edge
shared variable n_asce, n_asce_drq	:natural := 0;
signal	inv		:std_logic_vector(NIN-1 downto 0);
signal	ova,ovb	:std_logic_vector(NOUT-1 downto 0);

-- memory (64 KB, aliased on b_addr(15:0)) shared with the CPU model
type mem_t is array(0 to 32767) of std_logic_vector(15 downto 0);
shared variable mem	:mem_t;

-- coverage
type cnt_a is array(natural range <>) of natural;
shared variable cov_feat	:cnt_a(0 to 63) := (others=>0);
shared variable cov_cer	:cnt_a(0 to 31) := (others=>0);
shared variable cov_done	:cnt_a(0 to 3) := (others=>0);
shared variable cov_dack	:cnt_a(0 to 3) := (others=>0);
shared variable cov_chcyc	:cnt_a(0 to 3) := (others=>0);
shared variable n_switch,n_split_sw	:natural := 0;
shared variable ch_split	:cnt_a(0 to 3) := (others=>0);
shared variable n_buscyc,n_int,n_wd,n_rst,n_starts,n_ack_lat3,n_csr_reads :natural := 0;

-- feature indices
constant F_DUAL:integer:=0; constant F_SINGLE:integer:=1;
constant F_SZ0:integer:=2; -- 2..5 size 00..11
constant F_DPS0:integer:=6; constant F_DPS1:integer:=7;
constant F_RQ0:integer:=8; -- 8..11 reqg
constant F_CH0:integer:=12; constant F_CHARR:integer:=13; constant F_CHLNK:integer:=14;
constant F_CNT:integer:=15; constant F_INT:integer:=16; constant F_HLT:integer:=17;
constant F_SAB:integer:=18; constant F_DIR0:integer:=19; constant F_DIR1:integer:=20;
constant F_XRM0:integer:=21; -- 21..24 xrm
constant F_PCL0:integer:=25; -- 25..28 pcl
constant F_MAC0:integer:=29; -- 29..31
constant F_DAC0:integer:=32; -- 32..34
constant F_ILLEGAL:integer:=35; constant F_CNTLATE:integer:=36; constant F_PROTWR:integer:=37;
constant F_STRWORD:integer:=38; constant F_RESTART:integer:=39; constant F_L32:integer:=40;
constant F_PACK:integer:=41; constant F_CH3:integer:=42; constant F_SCSI:integer:=43;
constant F_DT0:integer:=44; -- 44..47 dtype
constant F_SELF:integer:=51; constant F_GCR:integer:=48; constant F_REGRD:integer:=49; constant F_CEOFF:integer:=50;

function hex(v:std_logic_vector) return string is
	constant n	:integer := (v'length+3)/4;
	variable x	:std_logic_vector(n*4-1 downto 0) := (others=>'0');
	variable s	:string(1 to n);
	variable d	:integer;
	constant H	:string(1 to 16) := "0123456789ABCDEF";
begin
	x(v'length-1 downto 0) := v;
	for i in 0 to n-1 loop
		if is_x(x(i*4+3 downto i*4)) then
			s(n-i) := 'X';
		else
			d := to_integer(unsigned(x(i*4+3 downto i*4)));
			s(n-i) := H(d+1);
		end if;
	end loop;
	return s;
end function;

procedure rnd(variable s1,s2:inout positive; n:integer; r:out integer) is
	variable u :real;
	variable t :integer;
begin
	uniform(s1,s2,u);
	t := integer(floor(u*real(n)));
	if t>=n then t:=n-1; end if;
	r := t;
end procedure;

function pack(o:outs_t) return std_logic_vector is
begin
	return o.b_addr & o.b_as & o.b_rwn & o.b_uds & o.b_lds & o.b_doe & o.b_conte &
		o.b_dout & o.dack & o.pclo & o.doneo & o.d_rd & o.d_wr & o.dtc & o.int & o.sab & o.ivect;
end function;

begin
	clk<=not clk after TCLK/2 when not done else '0';

	rstn<=cpu_rstn and not wd_rst;
	addrin<=A.b_addr when A.b_conte='1' else cpu_addr;
	-- X68K_top: b_rd/b_wr come from the memory map for whichever master drives
	-- the bus, so DMA cycles to E840xx reach the DMAC registers too.
	b_rd<=(not A.b_as and A.b_rwn) when A.b_conte='1' else cpu_rd;
	b_wr<=((not A.b_as and not A.b_rwn and not A.b_uds) & (not A.b_as and not A.b_rwn and not A.b_lds)) when A.b_conte='1' else cpu_wr;
	b_din<=mem_rdat when A.b_conte='1' else cpu_wdat;

	ua: entity work.DMA63450_orig port map(
		addrin=>addrin, m_as=>m_as, b_rd=>b_rd, b_wr=>b_wr,
		b_addr=>A.b_addr, b_as=>A.b_as, b_rwn=>A.b_rwn, b_uds=>A.b_uds, b_lds=>A.b_lds,
		b_dout=>A.b_dout, b_doe=>A.b_doe, b_din=>b_din, b_ack=>b_ack, b_conte=>A.b_conte,
		drq0=>drq(0), dack0=>A.dack(0), pcli0=>pcli(0), pclo0=>A.pclo(0), doneo0=>A.doneo(0),
		drq1=>drq(1), dack1=>A.dack(1), pcli1=>pcli(1), pclo1=>A.pclo(1), doneo1=>A.doneo(1),
		drq2=>drq(2), dack2=>A.dack(2), pcli2=>pcli(2), pclo2=>A.pclo(2), doneo2=>A.doneo(2),
		drq3=>drq(3), dack3=>A.dack(3), pcli3=>pcli(3), pclo3=>A.pclo(3), doneo3=>A.doneo(3),
		d_rd=>A.d_rd, d_wr=>A.d_wr, donei=>donei, dtc=>A.dtc, int=>A.int, ivect=>A.ivect,
		iack=>iack, clk=>clk, ce=>ce, is_ch3=>'0', scsi_mode=>scsi, rstn=>rstn, ch3_sabevt=>A.sab);

	ub: entity work.DMA63450 port map(
		addrin=>addrin, m_as=>m_as, b_rd=>b_rd, b_wr=>b_wr,
		b_addr=>B.b_addr, b_as=>B.b_as, b_rwn=>B.b_rwn, b_uds=>B.b_uds, b_lds=>B.b_lds,
		b_dout=>B.b_dout, b_doe=>B.b_doe, b_din=>b_din, b_ack=>b_ack, b_conte=>B.b_conte,
		drq0=>drq(0), dack0=>B.dack(0), pcli0=>pcli(0), pclo0=>B.pclo(0), doneo0=>B.doneo(0),
		drq1=>drq(1), dack1=>B.dack(1), pcli1=>pcli(1), pclo1=>B.pclo(1), doneo1=>B.doneo(1),
		drq2=>drq(2), dack2=>B.dack(2), pcli2=>pcli(2), pclo2=>B.pclo(2), doneo2=>B.doneo(2),
		drq3=>drq(3), dack3=>B.dack(3), pcli3=>pcli(3), pclo3=>B.pclo(3), doneo3=>B.doneo(3),
		d_rd=>B.d_rd, d_wr=>B.d_wr, donei=>donei, dtc=>B.dtc, int=>B.int, ivect=>B.ivect,
		iack=>iack, clk=>clk, ce=>ce, is_ch3=>'0', scsi_mode=>scsi, rstn=>rstn, ch3_sabevt=>B.sab);

	inv<=addrin & m_as & b_rd & b_wr & b_din & b_ack & drq & pcli & donei & iack & ce & rstn & scsi;

	-- every input settles by 1 ns after a rising edge, so the falling edge holds what B samples at the next one
	process(clk)begin
		if falling_edge(clk) then
			invc<=inv;
			cen<=ce or not rstn;
		end if;
	end process;
	cclk<=clk and cen;
	uc: entity work.DMA63450 port map(
		addrin=>invc(57 downto 34), m_as=>invc(33), b_rd=>invc(32), b_wr=>invc(31 downto 30),
		b_addr=>C.b_addr, b_as=>C.b_as, b_rwn=>C.b_rwn, b_uds=>C.b_uds, b_lds=>C.b_lds,
		b_dout=>C.b_dout, b_doe=>C.b_doe, b_din=>invc(29 downto 14), b_ack=>invc(13), b_conte=>C.b_conte,
		drq0=>invc(9), dack0=>C.dack(0), pcli0=>invc(5), pclo0=>C.pclo(0), doneo0=>C.doneo(0),
		drq1=>invc(10), dack1=>C.dack(1), pcli1=>invc(6), pclo1=>C.pclo(1), doneo1=>C.doneo(1),
		drq2=>invc(11), dack2=>C.dack(2), pcli2=>invc(7), pclo2=>C.pclo(2), doneo2=>C.doneo(2),
		drq3=>invc(12), dack3=>C.dack(3), pcli3=>invc(8), pclo3=>C.pclo(3), doneo3=>C.doneo(3),
		d_rd=>C.d_rd, d_wr=>C.d_wr, donei=>invc(4), dtc=>C.dtc, int=>C.int, ivect=>C.ivect,
		iack=>invc(3), clk=>cclk, ce=>invc(2), is_ch3=>'0', scsi_mode=>invc(0), rstn=>invc(1), ch3_sabevt=>C.sab);
	ovc<=pack(C);
	-- coverage of the AS-rise-on-ce-low case (values at the edge are the ones both instances sample)
	process
		variable as_l, ce_l, armed	:boolean := false;
	begin
		wait until rising_edge(clk);
		if(rstn='1')then
			if(m_as='1' and not as_l and not ce_l)then armed:=true; end if;
			if(m_as='0')then armed:=false; end if;
			if(armed and ce='1')then
				n_asce:=n_asce+1;
				if(drq/="0000")then n_asce_drq:=n_asce_drq+1; end if;
				armed:=false;
			end if;
		else
			armed:=false;
		end if;
		as_l:=m_as='1'; ce_l:=ce='1';
	end process;

	-- at the rising edge, before either instance updates: same state, same inputs
	process
		variable l	:line;
	begin
		wait until rising_edge(clk);
		if(cyc>2)then
			n_cecmp:=n_cecmp+1;
			if(cen='0')then n_ceoff:=n_ceoff+1; end if;
			if(ovb/=ovc)then
				write(l, string'("CE-GATE MISMATCH at cycle ")); write(l, cyc);
				write(l, string'("  B=")); write(l, hex(ovb)); write(l, string'("  C=")); write(l, hex(ovc));
				writeline(output, l);
				report "a register of rtl/dma moved without ce" severity failure;
			end if;
		end if;
	end process;
	ova<=pack(A);
	ovb<=pack(B);

	------------------------------------------------------------------
	-- compare every clock (at the falling edge: inputs and outputs settled)
	------------------------------------------------------------------
	process
		constant HN	:integer := 24;
		type hin_t is array(0 to HN-1) of std_logic_vector(NIN-1 downto 0);
		type hout_t is array(0 to HN-1) of std_logic_vector(NOUT-1 downto 0);
		variable hi	:hin_t;
		variable ha,hb	:hout_t;
		variable k,j	:integer;
		variable l	:line;
		variable lasdma	:std_logic := '1';
		variable lint	:std_logic := '0';
		variable lastch	:integer := 0;
	begin
		wait until falling_edge(clk);
		k := cyc mod HN;
		hi(k):=inv; ha(k):=ova; hb(k):=ovb;
		-- coverage from the reference outputs
		if(A.b_conte='1' and A.b_as='0' and lasdma='1')then
			n_buscyc:=n_buscyc+1;
			j := to_integer(unsigned(A.b_addr(21 downto 20)));
			cov_chcyc(j):=cov_chcyc(j)+1;
			if(j/=lastch)then
				n_switch:=n_switch+1;
				if(ch_split(lastch)=1)then n_split_sw:=n_split_sw+1; end if;
			end if;
			lastch:=j;
		end if;
		lasdma := A.b_as or not A.b_conte;
		if(A.int='1' and lint='0')then n_int:=n_int+1; end if;
		lint := A.int;
		if(ce='1')then
			for c in 0 to 3 loop
				if(A.doneo(c)='1')then cov_done(c):=cov_done(c)+1; end if;
			end loop;
		end if;
		for c in 0 to 3 loop
			if(A.dack(c)='1')then cov_dack(c):=cov_dack(c)+1; end if;
		end loop;
		if(ova/=ovb and cyc>2)then
			write(l, string'("MISMATCH at cycle ")); write(l, cyc);
			write(l, string'("  (seed ")); write(l, SEED); write(l, string'(")")); writeline(output, l);
			write(l, string'("cols: in=addrin24|as,rd,wr2|din16|ack,drq4,pcli4,donei,iack,ce,rstn,scsi  out=addr24|as,rwn,uds,lds,doe,conte|dout16|dack4|pclo4|doneo4|drd,dwr,dtc,int,sab|ivect8"));
			writeline(output, l);
			for i in HN-1 downto 0 loop
				j := (cyc-i) mod HN;
				if(cyc-i>=0)then
					write(l, cyc-i); write(l, string'(" in="));
					write(l, hex(hi(j)(57 downto 34))); write(l,character'(' '));
					write(l, hex(hi(j)(33 downto 30))); write(l,character'(' '));
					write(l, hex(hi(j)(29 downto 14))); write(l,character'(' '));
					for b in 13 downto 0 loop
						if(hi(j)(b)='1')then write(l,character'('1')); else write(l,character'('0')); end if;
					end loop;
					write(l, string'("  A=")); write(l, hex(ha(j)(70 downto 47))); write(l,character'(' '));
					write(l, hex(ha(j)(46 downto 41) & "00")); write(l,character'(' '));
					write(l, hex(ha(j)(40 downto 25))); write(l,character'(' '));
					write(l, hex(ha(j)(24 downto 13))); write(l,character'(' '));
					write(l, hex(ha(j)(12 downto 8) & "000")); write(l,character'(' '));
					write(l, hex(ha(j)(7 downto 0)));
					if(ha(j)/=hb(j))then
						write(l, string'("  B=")); write(l, hex(hb(j)(70 downto 47))); write(l,character'(' '));
						write(l, hex(hb(j)(46 downto 41) & "00")); write(l,character'(' '));
						write(l, hex(hb(j)(40 downto 25))); write(l,character'(' '));
						write(l, hex(hb(j)(24 downto 13))); write(l,character'(' '));
						write(l, hex(hb(j)(12 downto 8) & "000")); write(l,character'(' '));
						write(l, hex(hb(j)(7 downto 0)));
						write(l, string'("  diff=")); write(l, hex(ha(j) xor hb(j)));
					end if;
					writeline(output, l);
				end if;
			end loop;
			report "lockstep mismatch" severity failure;
		end if;
	end process;

	------------------------------------------------------------------
	-- clock enable, DRQ, PCL, DONE, IACK, watchdog
	------------------------------------------------------------------
	process(clk)
		variable s1	:positive := SEED*7+3;
		variable s2	:positive := SEED*13+11;
		variable r	:integer;
		type im_t is array(0 to 3) of integer;
		variable dmode	:im_t := (2,2,2,2);
		variable cerand	:integer := 0;
		variable wdc	:integer := 0;
		variable wdhold	:integer := 0;
	begin
		if rising_edge(clk) then
			cyc<=cyc+1;
			rnd(s1,s2,4000,r);
			if(r=0)then rnd(s1,s2,3,cerand); end if;
			if(CEMODE=1)then
				if(cyc mod 4=3)then ce<='1'; else ce<='0'; cov_feat(F_CEOFF):=cov_feat(F_CEOFF)+1; end if;
			elsif(cerand=2)then
				rnd(s1,s2,10,r);
				if(r<3)then ce<='0'; cov_feat(F_CEOFF):=cov_feat(F_CEOFF)+1; else ce<='1'; end if;
			else
				ce<='1';
			end if;
			for c in 0 to 3 loop
				rnd(s1,s2,3000,r);
				if(r=0)then rnd(s1,s2,5,dmode(c)); end if;
				case dmode(c) is
				when 0 => drq(c)<='0';
				when 1 => drq(c)<='1';
				when 2 => rnd(s1,s2,10,r); if(r=0)then drq(c)<=not drq(c); end if;
				when 3 => rnd(s1,s2,30,r); if(r=0)then drq(c)<='1'; else drq(c)<='0'; end if;
				when others => rnd(s1,s2,2,r); if(r=0)then drq(c)<=not drq(c); end if;
				end case;
				rnd(s1,s2,200,r);
				if(r=0)then pcli(c)<=not pcli(c); end if;
			end loop;
			rnd(s1,s2,2000,r);
			if(r=0)then donei<='1'; else donei<='0'; end if;
			rnd(s1,s2,150,r);
			if(r=0)then iack<='1'; else iack<='0'; end if;
			-- watchdog: the bus never comes back (e.g. single address mode stays in
			-- ST_BUSWAIT forever upstream) -> reset both devices
			if(wdhold>0)then
				wdhold:=wdhold-1;
				if(wdhold=0)then wd_rst<='0'; end if;
			elsif(A.b_conte='1')then
				wdc:=wdc+1;
				if(wdc>2000)then
					wd_rst<='1'; wdhold:=4; wdc:=0; n_wd:=n_wd+1;
				end if;
			else
				wdc:=0;
			end if;
		end if;
	end process;

	------------------------------------------------------------------
	-- memory and DTACK, following the reference device's strobes
	------------------------------------------------------------------
	process(clk)
		variable s1	:positive := SEED*17+5;
		variable s2	:positive := SEED*19+7;
		variable r,lat	:integer := 0;
		variable ma	:integer;
		variable w	:std_logic_vector(15 downto 0);
		variable strobe	:boolean;
	begin
		if rising_edge(clk) then
			ma := to_integer(unsigned(A.b_addr(15 downto 1)));
			strobe := A.b_conte='1' and (A.b_as='0' or A.b_uds='0' or A.b_lds='0');
			if(strobe)then
				if(lat=0)then
					if(b_ack='1' and A.b_as='0')then n_ack_lat3:=n_ack_lat3+1; end if;
					if(b_ack='1' and A.b_rwn='0' and A.b_as='0')then
						w := mem(ma);
						if(A.b_uds='0')then w(15 downto 8):=A.b_dout(15 downto 8); end if;
						if(A.b_lds='0')then w(7 downto 0):=A.b_dout(7 downto 0); end if;
						mem(ma) := w;
					end if;
					b_ack<='0';
				else
					lat:=lat-1;
				end if;
			else
				b_ack<='1';
				rnd(s1,s2,8,r);
				if(r<4)then lat:=0; elsif(r<6)then lat:=1; elsif(r<7)then lat:=2; else lat:=3; end if;
			end if;
			mem_rdat<=mem(ma);
		end if;
	end process;

	------------------------------------------------------------------
	-- CPU: programs channels, random traffic between DMA cycles
	------------------------------------------------------------------
	process
		variable s1	:positive := SEED*23+1;
		variable s2	:positive := SEED*29+9;
		variable r,r2,ch,n	:integer;
		variable rd	:std_logic_vector(15 downto 0);
		type cfg_t is record
			xrm,dtype,pcl,size,chain,reqg,mac,dac	:integer;
			dps,dir,btd,cnt,int,hlt	:integer;
			mtc,btc	:integer;
			mar,dar,bar	:integer;
		end record;
		variable cfg	:cfg_t;
		variable illegal	:integer;
		variable active	:std_logic_vector(3 downto 0) := "0000";

		function u16(i:integer) return std_logic_vector is
		begin
			return std_logic_vector(to_unsigned(i mod 65536,16));
		end function;

		function radr(c,reg:integer) return std_logic_vector is
		begin
			return x"E840" & std_logic_vector(to_unsigned(c,2)) & std_logic_vector(to_unsigned(reg,5)) & '0';
		end function;

		-- one CPU bus cycle; waits while the DMA owns the bus
		procedure bus_cycle(adr:std_logic_vector(23 downto 0); isrd:std_logic;
		                    wr:std_logic_vector(1 downto 0); d:std_logic_vector(15 downto 0);
		                    q:out std_logic_vector(15 downto 0)) is
			variable len	:integer;
		begin
			while(A.b_conte='1' or rstn='0')loop
				m_as<='1'; cpu_rd<='0'; cpu_wr<="00";
				wait until rising_edge(clk); wait for 1 ns;
			end loop;
			m_as<='0'; cpu_addr<=adr; cpu_rd<=isrd; cpu_wr<=wr; cpu_wdat<=d;
			rnd(s1,s2,4,len);
			for i in 0 to len+1 loop
				wait until rising_edge(clk); wait for 1 ns;
				-- ce=0 stretches the cycle so that the device sees it
				while(ce='0')loop wait until rising_edge(clk); wait for 1 ns; end loop;
			end loop;
			assert A.b_conte='0' report "model: DMA took the bus during a CPU cycle" severity failure;
			q := A.b_dout;
			-- release AS at a random phase of ce, so that it often rises on a ce-low edge
			rnd(s1,s2,4,len);
			for i in 1 to len loop
				wait until rising_edge(clk); wait for 1 ns;
			end loop;
			m_as<='1'; cpu_rd<='0'; cpu_wr<="00";
			rnd(s1,s2,65536,len); cpu_wdat<=u16(len);
			-- idle with AS high: up to 6 clocks, so AS stays high across the next ce edge
			rnd(s1,s2,6,len);
			for i in 0 to len loop
				wait until rising_edge(clk); wait for 1 ns;
			end loop;
		end procedure;

		procedure idle_cycle is
			variable q	:std_logic_vector(15 downto 0);
			variable x	:integer;
		begin
			rnd(s1,s2,65536,x);
			bus_cycle(x"00" & u16(x), '1', "00", x"0000", q);
		end procedure;

		procedure wreg(c,reg:integer; d:std_logic_vector(15 downto 0); wr:std_logic_vector(1 downto 0)) is
			variable q	:std_logic_vector(15 downto 0);
		begin
			bus_cycle(radr(c,reg), '0', wr, d, q);
		end procedure;

		procedure rreg(c,reg:integer; q:out std_logic_vector(15 downto 0)) is
		begin
			bus_cycle(radr(c,reg), '1', "00", x"0000", q);
			cov_feat(F_REGRD):=cov_feat(F_REGRD)+1;
		end procedure;

		procedure read_csr(c:integer) is
			variable q	:std_logic_vector(15 downto 0);
		begin
			rreg(c,0,q);
			n_csr_reads:=n_csr_reads+1;
			if(q(12)='1')then
				cov_cer(to_integer(unsigned(q(4 downto 0)))):=cov_cer(to_integer(unsigned(q(4 downto 0))))+1;
			end if;
			active(c):=q(11);
		end procedure;

		-- address region per channel: b_addr(21:20) identifies the channel
		procedure rand_addr(c:integer; even:boolean; v:out integer) is
			variable x	:integer;
		begin
			rnd(s1,s2,16#E000#,x);
			x := x + 16#010000# + 16#800# + c*16#100000#;
			if(even)then x := x - (x mod 2); end if;
			v := x;
		end procedure;

		procedure put_desc(a:integer; w:integer) is
		begin
			mem((a mod 65536)/2) := u16(w);
		end procedure;

		-- build an array or link table for channel c at 0x00F000+c*0x100
		procedure build_table(c:integer; link:boolean; n:integer; bar:out integer) is
			variable base,ta,m,cnt	:integer;
		begin
			base := 16#F000# + c*16#100#;
			ta := base;
			for i in 0 to n-1 loop
				rand_addr(c, true, m);
				rnd(s1,s2,4,cnt); cnt:=cnt+1;
				put_desc(ta,   m/65536);
				put_desc(ta+2, m mod 65536);
				put_desc(ta+4, cnt);
				if(link)then
					if(i=n-1)then
						put_desc(ta+6,0); put_desc(ta+8,0);
					else
						put_desc(ta+6,c*16); put_desc(ta+8,ta+10);
					end if;
					ta := ta+10;
				else
					ta := ta+6;
				end if;
			end loop;
			bar := base + c*16#100000#;
		end procedure;

		procedure program(c:integer) is
			variable q	:std_logic_vector(15 downto 0);
			variable dcr,ocr	:std_logic_vector(7 downto 0);
			variable x,bar	:integer;
			variable even	:boolean;
		begin
			-- clear status
			wreg(c,0,x"FF00","10");
			rnd(s1,s2,100,x);
			if(x<5)then cfg.dtype:=2+(x mod 2); else rnd(s1,s2,2,cfg.dtype); end if;
			rnd(s1,s2,3,x); if(x=0)then cfg.xrm:=0; elsif(x=1)then cfg.xrm:=2; else cfg.xrm:=3; end if;
			rnd(s1,s2,2,cfg.dps);
			rnd(s1,s2,4,cfg.pcl);
			rnd(s1,s2,2,cfg.dir);
			rnd(s1,s2,2,cfg.btd);
			rnd(s1,s2,4,cfg.reqg);
			rnd(s1,s2,3,cfg.mac);
			rnd(s1,s2,3,cfg.dac);
			rnd(s1,s2,3,x); if(x=0)then cfg.chain:=0; elsif(x=1)then cfg.chain:=2; else cfg.chain:=3; end if;
			if(cfg.dtype>=2)then
				if(cfg.dps=0)then cfg.size:=0; else cfg.size:=1; end if;
			else
				rnd(s1,s2,4,cfg.size);
				if(cfg.dps=1 and cfg.size=3)then cfg.size:=1; end if;
				if(cfg.dps=1 and cfg.size=0 and cfg.reqg>=2)then cfg.size:=1; end if;
			end if;
			rnd(s1,s2,16,cfg.mtc); cfg.mtc:=cfg.mtc+1;
			rnd(s1,s2,3,cfg.btc); cfg.btc:=cfg.btc+1;
			rnd(s1,s2,10,x); if(x<2)then cfg.cnt:=1; else cfg.cnt:=0; end if;
			if(cfg.chain/=0)then cfg.cnt:=0; end if;
			rnd(s1,s2,2,cfg.int);
			rnd(s1,s2,30,x); if(x=0)then cfg.hlt:=1; else cfg.hlt:=0; end if;
			even := cfg.size=1 or cfg.size=2;
			rand_addr(c, even, cfg.mar);
			rand_addr(c, even, cfg.dar);
			-- occasionally let the DMA access the DMAC registers themselves
			rnd(s1,s2,40,x);
			if(x=0)then rnd(s1,s2,128,x); cfg.mar:=16#E84000#+x*2; cov_feat(F_SELF):=cov_feat(F_SELF)+1;
			elsif(x=1)then rnd(s1,s2,128,x); cfg.dar:=16#E84000#+x*2; cov_feat(F_SELF):=cov_feat(F_SELF)+1; end if;
			if(cfg.chain=2)then build_table(c,false,cfg.btc,bar);
			elsif(cfg.chain=3)then rnd(s1,s2,3,x); build_table(c,true,x+1,bar);
			else rand_addr(c,true,bar); end if;
			cfg.bar := bar;
			-- illegal settings (~12%): pick one violation
			rnd(s1,s2,100,x);
			illegal := 0;
			if(x<12)then
				rnd(s1,s2,10,illegal); illegal:=illegal+1;
				case illegal is
				when 1 => cfg.xrm:=1;
				when 2 => cfg.mac:=3;
				when 3 => cfg.chain:=1;
				when 4 => cfg.chain:=0; cfg.mtc:=0;
				when 5 => cfg.chain:=2; cfg.btc:=0;
				when 6 => cfg.chain:=2; cfg.bar:=cfg.bar+1;
				when 7 => cfg.size:=1; cfg.mar:=cfg.mar-(cfg.mar mod 2)+1;
				when 8 => cfg.dtype:=0; cfg.dps:=1; cfg.size:=1; cfg.dar:=cfg.dar-(cfg.dar mod 2)+1;
				when 9 => cfg.dtype:=0; cfg.dps:=1; cfg.size:=3;
				when others => null; -- start through a word write (STR access error)
				end case;
				cov_feat(F_ILLEGAL):=cov_feat(F_ILLEGAL)+1;
			end if;
			dcr := std_logic_vector(to_unsigned(cfg.xrm,2)) & std_logic_vector(to_unsigned(cfg.dtype,2)) &
			       std_logic_vector(to_unsigned(cfg.dps,1)) & '0' & std_logic_vector(to_unsigned(cfg.pcl,2));
			ocr := std_logic_vector(to_unsigned(cfg.dir,1)) & std_logic_vector(to_unsigned(cfg.btd,1)) &
			       std_logic_vector(to_unsigned(cfg.size,2)) & std_logic_vector(to_unsigned(cfg.chain,2)) &
			       std_logic_vector(to_unsigned(cfg.reqg,2));
			wreg(c,2,dcr & ocr,"11");
			wreg(c,3,"0000" & std_logic_vector(to_unsigned(cfg.mac,2)) & std_logic_vector(to_unsigned(cfg.dac,2)) & x"00","10");
			wreg(c,5,u16(cfg.mtc),"11");
			wreg(c,6,u16(cfg.mar/65536),"11");
			wreg(c,7,u16(cfg.mar mod 65536),"11");
			wreg(c,10,u16(cfg.dar/65536),"11");
			wreg(c,11,u16(cfg.dar mod 65536),"11");
			wreg(c,13,u16(cfg.btc),"11");
			wreg(c,14,u16(cfg.bar/65536),"11");
			wreg(c,15,u16(cfg.bar mod 65536),"11");
			rnd(s1,s2,8,x); wreg(c,20,u16(x),"01");
			rnd(s1,s2,8,x); wreg(c,24,u16(x),"01");
			rnd(s1,s2,8,x); wreg(c,28,u16(x),"01");
			rnd(s1,s2,256,x); wreg(c,18,u16(x),"01");
			rnd(s1,s2,256,x); wreg(c,19,u16(x),"01");
			rnd(s1,s2,4,x); wreg(c,22,u16(x),"01");
			-- coverage of what is being started
			if(illegal=0)then
				if(cfg.dtype>=2)then cov_feat(F_SINGLE):=cov_feat(F_SINGLE)+1; else cov_feat(F_DUAL):=cov_feat(F_DUAL)+1; end if;
				cov_feat(F_DT0+cfg.dtype):=cov_feat(F_DT0+cfg.dtype)+1;
				cov_feat(F_SZ0+cfg.size):=cov_feat(F_SZ0+cfg.size)+1;
				cov_feat(F_DPS0+cfg.dps):=cov_feat(F_DPS0+cfg.dps)+1;
				cov_feat(F_RQ0+cfg.reqg):=cov_feat(F_RQ0+cfg.reqg)+1;
				if(cfg.chain=0)then cov_feat(F_CH0):=cov_feat(F_CH0)+1;
				elsif(cfg.chain=2)then cov_feat(F_CHARR):=cov_feat(F_CHARR)+1;
				else cov_feat(F_CHLNK):=cov_feat(F_CHLNK)+1; end if;
				cov_feat(F_CNT):=cov_feat(F_CNT)+cfg.cnt;
				cov_feat(F_INT):=cov_feat(F_INT)+cfg.int;
				cov_feat(F_HLT):=cov_feat(F_HLT)+cfg.hlt;
				cov_feat(F_DIR0+cfg.dir):=cov_feat(F_DIR0+cfg.dir)+1;
				cov_feat(F_XRM0+cfg.xrm):=cov_feat(F_XRM0+cfg.xrm)+1;
				cov_feat(F_PCL0+cfg.pcl):=cov_feat(F_PCL0+cfg.pcl)+1;
				cov_feat(F_MAC0+cfg.mac):=cov_feat(F_MAC0+cfg.mac)+1;
				cov_feat(F_DAC0+cfg.dac):=cov_feat(F_DAC0+cfg.dac)+1;
				if(cfg.dtype<2 and cfg.dps=0 and cfg.size=2)then cov_feat(F_L32):=cov_feat(F_L32)+1; end if;
				if(cfg.dtype<2 and cfg.dps=1 and cfg.size=0)then cov_feat(F_PACK):=cov_feat(F_PACK)+1; end if;
				if(c=3)then cov_feat(F_CH3):=cov_feat(F_CH3)+1; end if;
				if(c=1 and scsi='1')then cov_feat(F_SCSI):=cov_feat(F_SCSI)+1; end if;
			end if;
			n_starts:=n_starts+1;
			if(cfg.dtype<2 and ((cfg.dps=1 and cfg.size=2) or (cfg.dps=0 and cfg.size=1)))then ch_split(c):=1; else ch_split(c):=0; end if;
			-- start
			x := 16#80# + cfg.cnt*16#40# + cfg.hlt*16#20# + cfg.int*16#08#;
			if(illegal=10)then
				wreg(c,3,u16(x),"11");
				cov_feat(F_STRWORD):=cov_feat(F_STRWORD)+1;
			else
				wreg(c,3,u16(x),"01");
			end if;
			active(c):='1';
		end procedure;

		variable scen	:integer := 0;
		variable q	:std_logic_vector(15 downto 0);
		variable steps,x	:integer;
		variable l	:line;
	begin
		cpu_rstn<='0';
		for i in 0 to 32767 loop
			rnd(s1,s2,65536,x); mem(i):=u16(x);
		end loop;
		for i in 0 to 4 loop wait until rising_edge(clk); wait for 1 ns; end loop;
		cpu_rstn<='1';
		while(cyc<NCYC)loop
			scen:=scen+1;
			rnd(s1,s2,12,x);
			if(x=0)then
				cpu_rstn<='0'; n_rst:=n_rst+1;
				for i in 0 to 3 loop wait until rising_edge(clk); wait for 1 ns; end loop;
				cpu_rstn<='1';
				active:="0000";
			end if;
			rnd(s1,s2,3,x);
			if(x=0)then scsi<=not scsi; end if;
			-- GCR (only channel 3's copy is used by the limited-rate logic)
			rnd(s1,s2,16,x); wreg(3,31,u16(x),"01"); cov_feat(F_GCR):=cov_feat(F_GCR)+1;
			for c in 0 to 3 loop
				rnd(s1,s2,10,x);
				if(x<7)then program(c); end if;
			end loop;
			rnd(s1,s2,600,steps); steps:=steps+60;
			for st in 0 to steps loop
				exit when cyc>=NCYC;
				rnd(s1,s2,1000,x);
				rnd(s1,s2,4,ch);
				if(x<800)then
					idle_cycle;
				elsif(x<860)then
					rnd(s1,s2,32,r2); rreg(ch,r2,q);
				elsif(x<900)then
					read_csr(ch);
				elsif(x<915)then
					-- clear status
					wreg(ch,0,x"FF00","10");
				elsif(x<930)then
					-- halt / resume
					rnd(s1,s2,2,r2);
					wreg(ch,3,u16(r2*16#20# + 16#08#),"01");
					cov_feat(F_HLT):=cov_feat(F_HLT)+r2;
				elsif(x<935)then
					-- software abort
					wreg(ch,3,x"0010","01");
					cov_feat(F_SAB):=cov_feat(F_SAB)+1;
				elsif(x<955)then
					-- continue mode: next block (BAR/BTC) then CNT
					rand_addr(ch,true,r2);
					wreg(ch,14,u16(r2/65536),"11");
					wreg(ch,15,u16(r2 mod 65536),"11");
					rnd(s1,s2,5,r2); wreg(ch,13,u16(r2+1),"11");
					wreg(ch,3,x"0048","01");
					cov_feat(F_CNTLATE):=cov_feat(F_CNTLATE)+1;
				elsif(x<970)then
					-- random register write (protected while active -> error)
					rnd(s1,s2,32,r2); rnd(s1,s2,65536,n);
					rnd(s1,s2,3,x);
					if(x=0)then wreg(ch,r2,u16(n),"11");
					elsif(x=1)then wreg(ch,r2,u16(n),"10");
					else wreg(ch,r2,u16(n),"01"); end if;
					cov_feat(F_PROTWR):=cov_feat(F_PROTWR)+1;
				elsif(x<990)then
					-- restart a channel (clear status first, or not)
					read_csr(ch);
					rnd(s1,s2,3,x);
					if(x>0)then wreg(ch,0,x"FF00","10"); end if;
					if(active(ch)='0' or x=0)then
						program(ch);
						cov_feat(F_RESTART):=cov_feat(F_RESTART)+1;
					end if;
				else
					-- bare STR (ch3 STRpend path, start-while-active error)
					wreg(ch,3,x"0088","01");
				end if;
			end loop;
		end loop;
		done<=true;
		write(l, string'("PASS: ")); write(l, cyc); write(l, string'(" clocks, seed ")); write(l, SEED);
		write(l, string'(", scenarios ")); write(l, scen); writeline(output,l);
		write(l, string'("ce-gate checks ")); write(l, n_cecmp); write(l, string'(" (ce low on ")); write(l, n_ceoff);
		write(l, string'(")")); writeline(output,l);
		assert n_ceoff>0 report "ce-gate check never saw ce low" severity failure;
		write(l, string'("AS rises on ce-low edges held to the next ce ")); write(l, n_asce);
		write(l, string'(" (with DRQ up ")); write(l, n_asce_drq); write(l, string'("), cemode ")); write(l, CEMODE);
		writeline(output,l);
		assert CEMODE=0 or n_asce_drq>0 report "cemode 1 never held AS across a ce edge with DRQ up" severity failure;
		write(l, string'("starts ")); write(l, n_starts); write(l, string'(", DMA bus cycles ")); write(l, n_buscyc);
		write(l, string'(", int rises ")); write(l, n_int); write(l, string'(", watchdog resets ")); write(l, n_wd);
		write(l, string'(", cpu resets ")); write(l, n_rst); write(l, string'(", acked DMA strobes ")); write(l, n_ack_lat3);
		writeline(output,l);
		write(l, string'("doneo per ch ")); for c in 0 to 3 loop write(l, cov_done(c)); write(l,character'(' ')); end loop;
		write(l, string'(" DMA bus cycles per ch ")); for c in 0 to 3 loop write(l, cov_chcyc(c)); write(l,character'(' ')); end loop;
		write(l, string'(" owner switches ")); write(l, n_switch);
		write(l, string'(" (away from split-operand mode ")); write(l, n_split_sw); write(l, string'(")"));
		write(l, string'(" dack cycles per ch ")); for c in 0 to 3 loop write(l, cov_dack(c)); write(l,character'(' ')); end loop;
		writeline(output,l);
		write(l, string'("feat ")); for i in 0 to 51 loop write(l, i); write(l,character'(':')); write(l, cov_feat(i)); write(l,character'(' ')); end loop;
		writeline(output,l);
		write(l, string'("CER seen ")); for i in 0 to 31 loop if(cov_cer(i)>0)then write(l, string'("0x")); write(l, hex(std_logic_vector(to_unsigned(i,8)))); write(l,character'(':')); write(l, cov_cer(i)); write(l,character'(' ')); end if; end loop;
		writeline(output,l);
		wait;
	end process;

end sim;
