-- SPDX-License-Identifier: GPL-3.0-or-later
-- Floppy testbench: one scripted X68000-side scenario (FDC commands through the CPU ports, data
-- through a DMA model) against fdu (DUT=0) or upstream diskemu_misterFDC (DUT=1, XDF only), with
-- the image served by a behavioural model of MiSTer's sd_* sector interface. Every check prints
-- "CHECK FAIL ..." when it fails; the run ends with PASS or FAIL. Events go to <SCEN>.log.
LIBRARY IEEE;
USE IEEE.STD_LOGIC_1164.ALL;
USE IEEE.STD_LOGIC_ARITH.ALL;
USE IEEE.STD_LOGIC_UNSIGNED.ALL;
USE STD.TEXTIO.ALL;

entity tb_fdu is
generic(
	SCEN	:string		:="d88_read";
	DUT		:integer	:=0;
	D88REAL	:integer	:=0;	-- 1: fdu's d88_real (the real drive's rotation) in any scenario
	WAITS	:integer	:=0;	-- 1: the head-move and byte waits (the menu's real XDF/DIM drive) in any scenario
	SDLAT	:integer	:=2		-- microseconds from an sd_* request to its ack (the Pocket's bridge is much slower)
);
end tb_fdu;

architecture sim of tb_fdu is
function eq(a, b :string) return boolean is begin
	return a'length=b'length and a=b;
end function;
function pre(a, p :string) return boolean is
constant x	:string(1 to a'length)	:=a;
begin
	return a'length>=p'length and x(1 to p'length)=p;
end function;
function img_of(s :string) return string is begin
	if(pre(s, "xdf_"))then return "test.xdf.txt";
	elsif(eq(s, "d88_read") or eq(s, "read_past_data"))then return "odd.d88.txt";
	else return "test.d88.txt"; end if;
end function;

function lat_of(s :string; d :integer) return integer is begin
	if(eq(s, "d88_stream"))then return 3000; else return d; end if;	-- a Pocket-like bridge for the streaming check
end function;

constant	IMG		:string		:=img_of(SCEN);
constant	LAT		:integer	:=lat_of(SCEN, SDLAT);
constant	ISD88	:boolean	:=not pre(SCEN, "xdf_");
constant	TCLK	:time	:=25 ns;
signal	clk		:std_logic	:='0';
signal	rstn	:std_logic	:='0';
signal	frstn	:std_logic	:='1';	-- controller-only reset (the 68000 RESET instruction)
signal	ct2		:std_logic	:='0';	-- OPM CT2 force-ready
signal	crstn	:std_logic;
signal	real_s	:std_logic;
signal	motor	:std_logic	:='1';
signal	mrstn	:std_logic	:='1';	-- media-only reset (dem_rstn)
signal	drstn	:std_logic;
signal	done	:boolean	:=false;
-- CPU / DMA bus
signal	RDn, WRn, CSn, A0, DACKn	:std_logic	:='1';
signal	TC	:std_logic	:='0';
signal	WDAT	:std_logic_vector(7 downto 0)	:=(others=>'0');
signal	RDAT	:std_logic_vector(7 downto 0);
signal	DRQ, INTn, DATOE	:std_logic;
signal	indisk	:std_logic_vector(1 downto 0);
-- sd interface
signal	mounted	:std_logic_vector(1 downto 0)	:="00";
signal	ro		:std_logic_vector(1 downto 0);
signal	imgsize	:std_logic_vector(31 downto 0)	:=(others=>'0');
signal	lba		:std_logic_vector(31 downto 0);
signal	sd_rd, sd_wr, sd_ack	:std_logic_vector(1 downto 0);
signal	baddr	:std_logic_vector(8 downto 0)	:=(others=>'0');
signal	bdout, bdin	:std_logic_vector(7 downto 0);
signal	bwr		:std_logic	:='0';
signal	wr_seen	:boolean	:=false;
signal	nwr		:integer	:=0;		-- image write-backs (sd_wr requests) so far
signal	dirty	:std_logic;
-- clocks the X68000 top provides
signal	hmssft, bitsft	:std_logic	:='0';
signal	txw, skw, isd	:std_logic;
signal	c_RDn, c_WRn, d_RDn, d_WRn	:std_logic	:='1';
signal	c_WDAT, d_WDAT	:std_logic_vector(7 downto 0)	:=(others=>'0');
signal	dma_total	:integer	:=0;
signal	dma_n	:integer	:=0;
signal	dma_wr	:std_logic	:='0';
signal	dma_en	:std_logic	:='0';
-- old path extra wires
signal	o_mist_rd, o_mist_wr, o_ack, o_mnt, o_ro	:std_logic_vector(3 downto 0);
signal	o_rdy	:std_logic_vector(1 downto 0);
signal	o_mfm	:std_logic;
signal	o_fmterr	:std_logic;
signal	o_imgsize	:std_logic_vector(63 downto 0);

type mem_t is array(0 to 2**21-1) of integer range 0 to 255;
shared variable mem, mem0	:mem_t;		-- image, and its copy as loaded
type buf_t is array(0 to 16383) of integer range 0 to 255;
shared variable t_cyl	:time;
shared variable rbuf, wbuf	:buf_t;		-- bytes the DMA read, bytes it writes
file	logfile	:text open write_mode is SCEN & ".log";

procedure logl(s :string) is
variable l	:line;
begin
	write(l, now / 1 ns);
	write(l, string'(" "));
	write(l, s);
	writeline(logfile, l);
end procedure;
function hx(v :std_logic_vector(7 downto 0)) return string is
constant h	:string(1 to 16)	:="0123456789ABCDEF";
begin
	return h(conv_integer(v(7 downto 4))+1) & h(conv_integer(v(3 downto 0))+1);
end function;

begin
	clk<=not clk after TCLK/2 when not done;
	RDn<=c_RDn and d_RDn;
	WRn<=c_WRn and d_WRn;
	WDAT<=d_WDAT when d_WRn='0' else c_WDAT;
	-- xdf_seek runs with the head-move and byte waits of the real drive
	txw<='1' when WAITS=1 or eq(SCEN, "xdf_seek") else '0';
	skw<='1' when WAITS=1 or eq(SCEN, "xdf_seek") else '0';
	isd<='1' when ISD88 else '0';
	real_s<='1' when D88REAL=1 or eq(SCEN, "d88_rotation_real") else '0';
	ro<="01" when eq(SCEN, "ro_write") else "00";

	-- 2 kHz head-move and 62 kHz byte shifts, as X68K_top's sftclk instances
	process begin
		wait for 500 us; wait until rising_edge(clk); hmssft<='1'; wait until rising_edge(clk); hmssft<='0';
	end process;
	process begin
		wait for 16 us; wait until rising_edge(clk); bitsft<='1'; wait until rising_edge(clk); bitsft<='0';
	end process;

	------------------------------------------------------------------ the device
	crstn<=rstn and frstn;
	drstn<=rstn and mrstn;
	g_new: if DUT=0 generate
		u: entity work.fdu generic map(40000) port map(
			RDn=>RDn, WRn=>WRn, CSn=>CSn, A0=>A0, WDAT=>WDAT, RDAT=>RDAT, DATOE=>DATOE,
			DACKn=>DACKn, DRQ=>DRQ, TC=>TC, INTn=>INTn,
			fd_motor=>motor, dsel=>"00", eject=>"00", indisk=>indisk, mfm=>open,
			seekwait=>skw, txwait=>txw, hmssft=>hmssft, bitsft=>bitsft, is_d88=>isd,
			mist_mounted=>mounted, mist_readonly=>ro, mist_imgsize=>imgsize,
			mist_lba=>lba, mist_rd=>sd_rd, mist_wr=>sd_wr, mist_ack=>sd_ack,
			mist_buffaddr=>baddr, mist_buffdout=>bdout, mist_buffdin=>bdin,
			mist_buffwr=>bwr, dirty=>dirty, sys_ce=>'1', clk=>clk, rstn=>crstn, dem_rstn=>drstn, d88_real=>real_s, opm_ct2=>ct2
		);
	end generate;
	g_old: if DUT=1 generate
		dirty<='0';
		o_mnt<="00" & mounted;
		o_ack<="00" & sd_ack;
		o_ro<="00" & ro;
		sd_rd<=o_mist_rd(1 downto 0);
		sd_wr<=o_mist_wr(1 downto 0);
		o_rdy<=indisk;
		o_fmterr<=not o_mfm;
		o_imgsize<=x"00000000" & imgsize;
		u: entity work.diskemu_misterFDC generic map(40000,100,7,5) port map(
			sasi_din=>x"00", sasi_dout=>open, sasi_sel=>'0', sasi_bsy=>open, sasi_req=>open,
			sasi_ack=>'0', sasi_io=>open, sasi_cd=>open, sasi_msg=>open, sasi_rst=>'0',
			sxs0_idsel=>open, sxs0_cap=>open, sxs0_lba=>(others=>'0'), sxs0_rdreq=>'0',
			sxs0_wrreq=>'0', sxs0_syncreq=>'0', sxs0_sectaddr=>(others=>'0'),
			sxs0_rddat=>open, sxs0_wrdat=>x"00", sxs0_bufbusy=>open,
			fdc_tracks=>"1001101", fdc_sects=>"01000",
			fdc_act_tracks=>open, fdc_act_sects=>open, fdc_act_ismode=>open,
			fdc_RDn=>RDn, fdc_WRn=>WRn, fdc_CSn=>CSn, fdc_A0=>A0, fdc_WDAT=>WDAT,
			fdc_RDAT=>RDAT, fdc_DATOE=>DATOE, fdc_DACKn=>DACKn, fdc_DRQ=>DRQ,
			fdc_TC=>TC, fdc_INTn=>INTn, fdc_WAITIN=>'0',
			fdc_indisk=>indisk, fdc_usel=>open, fdc_mfm=>o_mfm, fdc_sectsize=>open,
			fdc_ready=>o_rdy,
			fdc_dsel=>"00", fdc_hmssft=>hmssft, fdc_bitsft=>bitsft, fdc_fmterr=>o_fmterr,
			fdc_eject=>"00", fdc_seekwait=>skw, fdc_txwait=>txw,
			fdc_ismode=>'0', fdc_sys_ce=>'1', fdc_rxN=>x"03",
			sram_cs=>'0', sram_addr=>(others=>'0'), sram_rdat=>open, sram_wdat=>(others=>'0'),
			sram_rd=>'0', sram_wr=>"00", sram_wp=>'0', sram_ld=>'0', sram_st=>'0',
			sram_ram_addr_a=>open, sram_ram_addr_b=>open, sram_ram_byteena_a=>open,
			sram_ram_data_a=>open, sram_ram_data_b=>open, sram_ram_wren_a=>open,
			sram_ram_wren_b=>open, sram_ram_q_a=>(others=>'0'), sram_ram_q_b=>(others=>'0'),
			mist_mounted=>o_mnt, mist_readonly=>o_ro, mist_imgsize=>o_imgsize,
			mist_lba=>lba, mist_rd=>o_mist_rd, mist_wr=>o_mist_wr, mist_ack=>o_ack,
			mist_buffaddr=>baddr, mist_buffdout=>bdout, mist_buffdin=>bdin,
			mist_buffwr=>bwr,
			initdone=>open, busy=>open, sclk=>clk, prstn=>crstn, srstn=>drstn
		);
	end generate;

	process begin
		wait until rising_edge(clk) and (sd_wr(0)='1' or sd_wr(1)='1');
		wr_seen<=true;
		nwr<=nwr+1;
		wait until rising_edge(clk) and sd_wr(0)/='1' and sd_wr(1)/='1';
	end process;

	------------------------------------------------------------------ sd_* model
	-- ponytail: fixed 2 us request latency, one byte every 2 clocks (MiSTer's HPS is faster or slower)
	process
	file f	:text;
	variable l	:line;
	variable n, v	:integer;
	variable u	:integer;
	variable a	:integer;
	variable isrd	:boolean;
	begin
		file_open(f, IMG, read_mode);
		readline(f, l); read(l, n);
		for i in 0 to n-1 loop
			readline(f, l); read(l, v); mem(i):=v; mem0(i):=v;
		end loop;
		file_close(f);
		if(eq(SCEN, "d88_header_wp"))then
			-- D88 header byte 0x1A: write protect (0x10), the MiSTer read-only flag left clear
			mem(16#1a#):=16#10#; mem0(16#1a#):=16#10#;
		end if;
		if(ISD88)then
			imgsize<=conv_std_logic_vector(n, 32);
		else
			imgsize<=x"00134000";	-- full 2HD XDF size; only the first cylinders exist
		end if;
		sd_ack<="00";
		wait until rstn='1';
		wait for 1 us;
		mounted<="01";
		loop
			-- '1' tests: upstream leaves mist_wr(1) without reset (power-up 0 on the FPGA, 'U' here)
			wait until rising_edge(clk) and (sd_rd(0)='1' or sd_rd(1)='1' or sd_wr(0)='1' or sd_wr(1)='1');
			if(sd_rd(1)='1' or sd_wr(1)='1')then u:=1; else u:=0; end if;
			isrd:=sd_rd(u)='1';
			logl((integer'image(conv_integer(lba(11 downto 0)))) & " SDREQ " & (boolean'image(isrd)));
			wait for LAT * 1 us;
			wait until rising_edge(clk);
			sd_ack(u)<='1';
			wait until rising_edge(clk);
			wait until rising_edge(clk);	-- hps_io: data follows the ack
			a:=conv_integer(lba(11 downto 0))*512;
			if(isrd)then
				for i in 0 to 511 loop
					baddr<=conv_std_logic_vector(i,9);
					bdout<=conv_std_logic_vector(mem(a+i),8);
					bwr<='1';
					wait until rising_edge(clk);
					bwr<='0';
					wait until rising_edge(clk);
				end loop;
			else
				for i in 0 to 511 loop
					baddr<=conv_std_logic_vector(i,9);
					wait until rising_edge(clk);
					wait until rising_edge(clk);
					mem(a+i):=conv_integer(bdin);
				end loop;
			end if;
			sd_ack<="00";
			wait until rising_edge(clk);
		end loop;
	end process;

	------------------------------------------------------------------ DMA channel (X68000 HD63450 model)
	process
	variable c	:integer;
	begin
		wait until rising_edge(clk);
		if(dma_en='0')then
			dma_n<=0;
		elsif(DRQ='1')then
			c:=dma_n;
			wait for 200 ns;		-- arbitration and bus cycle start
			wait until rising_edge(clk);
			DACKn<='0';
			if(dma_wr='1')then
				d_WDAT<=conv_std_logic_vector(wbuf(c), 8);
				d_WRn<='0';
			else
				d_RDn<='0';
			end if;
			if(c=dma_total-1)then TC<='1'; end if;
			for i in 1 to 6 loop wait until rising_edge(clk); end loop;
			if(dma_wr='0')then
				rbuf(c):=conv_integer(RDAT);
			end if;
			d_RDn<='1'; d_WRn<='1'; DACKn<='1'; TC<='0';
			dma_n<=c+1;
			wait until rising_edge(clk);
		end if;
	end process;

	------------------------------------------------------------------ CPU script
	process
	type bytes_t is array(natural range <>) of std_logic_vector(7 downto 0);
	variable res	:bytes_t(0 to 15);
	variable resn	:integer;
	variable moved	:integer;		-- bytes the DMA moved in the last command
	variable failed	:boolean	:=false;
	variable nchk	:integer	:=0;		-- checks evaluated (a compound check counts once)

	variable a, b	:integer;
	variable m		:std_logic_vector(7 downto 0);
	variable cbv	:bytes_t(0 to 8);
	variable t0		:time;
	variable nw		:integer;

	procedure cyc(n :integer) is begin
		for i in 1 to n loop wait until rising_edge(clk); end loop;
	end procedure;
	procedure say(s :string) is
	variable l	:line;
	begin
		write(l, s); writeline(output, l);
	end procedure;
	procedure chk(c :boolean; s :string) is begin
		nchk:=nchk+1;
		if(not c)then
			failed:=true;
			say("CHECK FAIL " & s);
			logl("CHECK FAIL " & s);
		end if;
	end procedure;
	procedure msr(variable v :out std_logic_vector(7 downto 0)) is begin
		wait until rising_edge(clk); CSn<='0'; A0<='0'; c_RDn<='0';
		cyc(3); v:=RDAT; CSn<='1'; c_RDn<='1'; cyc(2);
	end procedure;
	procedure wcmd(b :std_logic_vector(7 downto 0)) is
	variable m	:std_logic_vector(7 downto 0);
	begin
		loop msr(m); exit when m(7)='1' and m(6)='0'; end loop;
		CSn<='0'; A0<='1'; c_WDAT<=b; c_WRn<='0'; cyc(4); c_WRn<='1'; CSn<='1'; cyc(4);
	end procedure;
	procedure rres(name :string) is
	variable m	:std_logic_vector(7 downto 0);
	variable l	:line;
	begin
		write(l, name);
		resn:=0;
		loop
			loop msr(m); exit when m(7)='1'; end loop;
			exit when m(6)='0' or m(4)='0';
			CSn<='0'; A0<='1'; c_RDn<='0'; cyc(4);
			write(l, string'(" ")); write(l, hx(RDAT));
			res(resn):=RDAT; resn:=resn+1;
			c_RDn<='1'; CSn<='1'; cyc(4);
		end loop;
		logl(l.all);
		deallocate(l);
	end procedure;
	-- result bytes start with exp (ST0, ST1, ST2 and as many of C, H, R, N as given)
	procedure chkres(name :string; exp :bytes_t) is
	variable l	:line;
	variable good	:boolean;
	variable k	:integer;
	begin
		good:=resn>=exp'length;
		k:=0;
		for i in exp'range loop
			if(good and res(k)/=exp(i))then good:=false; end if;
			k:=k+1;
		end loop;
		if(not good)then
			write(l, name & " result");
			for i in 0 to resn-1 loop write(l, string'(" ")); write(l, hx(res(i))); end loop;
			write(l, string'(", expected"));
			for i in exp'range loop write(l, string'(" ")); write(l, hx(exp(i))); end loop;
			chk(false, l.all);
			deallocate(l);
		else
			chk(true, "");
		end if;
	end procedure;
	procedure chkst2(name :string; bit :integer) is begin
		chk(resn>=3 and res(2)(bit)='1', name & " ST2 bit " & integer'image(bit) & " not set: ST2=" & hx(res(2)));
	end procedure;
	-- the DMA read n bytes equal to the image from offset a
	procedure chkdata(name :string; a, n :integer; o :integer := 0) is begin
		for i in 0 to n-1 loop
			if(rbuf(o+i)/=mem(a+i))then
				chk(false, name & " data byte " & integer'image(o+i) & " = " & integer'image(rbuf(o+i)) &
					", image " & integer'image(mem(a+i)));
				return;
			end if;
		end loop;
		chk(true, "");
	end procedure;
	-- the image equals its loaded copy, except n bytes at offset a which equal wbuf
	procedure chkimg(name :string; a, n :integer) is begin
		for i in 0 to 2**21-1 loop
			if(i>=a and i<a+n)then
				if(mem(i)/=wbuf(i-a))then
					chk(false, name & " image byte " & integer'image(i) & " = " & integer'image(mem(i)) &
						", written " & integer'image(wbuf(i-a)));
					return;
				end if;
			elsif(mem(i)/=mem0(i))then
				chk(false, name & " image byte " & integer'image(i) & " changed to " & integer'image(mem(i)) &
					" from " & integer'image(mem0(i)));
				return;
			end if;
		end loop;
		chk(true, "");
	end procedure;
	procedure wint is begin
		if(INTn='1')then wait until INTn='0'; end if;
		logl("INT");
	end procedure;
	procedure sense(name :string; pcn :integer; hd :std_logic_vector(7 downto 0) := x"00") is begin
		wint; wcmd(x"08"); rres("SIS");
		chkres(name, (x"20" or (hd and x"04"), conv_std_logic_vector(pcn, 8)));
	end procedure;
	procedure recal is begin
		logl("CMD RECAL");
		wcmd(x"07"); wcmd(x"00"); sense("RECAL", 0);
	end procedure;
	procedure seek(hd :std_logic_vector(7 downto 0); c :integer) is begin
		logl("CMD SEEK" & integer'image(c));
		wcmd(x"0f"); wcmd(hd); wcmd(conv_std_logic_vector(c, 8)); sense("SEEK", c, hd);
	end procedure;
	procedure readid(hd :std_logic_vector(7 downto 0)) is begin
		logl("CMD READID");
		wcmd(x"4a"); wcmd(hd); rres("RES");
	end procedure;
	-- a command with a data phase: the bytes, then DMA moves nbytes (TC on the last one)
	procedure cmd(name :string; cb :bytes_t; nbytes :integer; wr :std_logic) is
	variable l	:line;
	begin
		dma_total<=nbytes; dma_wr<=wr;
		wait until rising_edge(clk);
		dma_en<='1';
		logl("CMD " & name);
		for i in cb'range loop wcmd(cb(i)); end loop;
		wait until INTn='0';
		moved:=dma_n;
		dma_en<='0';
		write(l, string'("DATA ")); write(l, dma_n);
		logl(l.all); deallocate(l);
		rres("RES");
	end procedure;
	-- read/write data family: 9 command bytes, GPL 0x1B, DTL (or STP) as given
	procedure xfer(name :string; c0, hd, c, h, r, n, eot :std_logic_vector(7 downto 0); nbytes :integer;
		wr :std_logic; dtl :std_logic_vector(7 downto 0) := x"ff") is
	begin
		cmd(name, (c0, hd, c, h, r, n, eot, x"1b", dtl), nbytes, wr);
	end procedure;
	procedure fill_xor is begin
		for i in 0 to 16383 loop wbuf(i):=conv_integer(conv_std_logic_vector(i, 8) xor x"a5"); end loop;
	end procedure;
	procedure chk_rbuf_wbuf(name :string; n :integer) is begin
		for i in 0 to n-1 loop
			if(rbuf(i)/=wbuf(i))then
				chk(false, name & " data byte " & integer'image(i) & " = " & integer'image(rbuf(i)) &
					", written " & integer'image(wbuf(i)));
				return;
			end if;
		end loop;
		chk(true, "");
	end procedure;
	procedure chk_rbuf_wbuf_at(o :integer) is begin
		for i in 0 to 1023 loop
			if(rbuf(o+i)/=wbuf(i))then
				chk(false, "data byte " & integer'image(o+i) & " = " & integer'image(rbuf(o+i)) &
					", written " & integer'image(wbuf(i)));
				return;
			end if;
		end loop;
		chk(true, "");
	end procedure;
	-- the image equals its loaded copy, except the n-byte sectors at offs(k), which equal wbuf from k*n
	type ints_t is array(natural range <>) of integer;
	procedure chkimg_secs(name :string; offs :ints_t; n :integer) is
	variable k	:integer;
	begin
		for i in 0 to 2**21-1 loop
			k:=-1;
			for j in offs'range loop
				if(i>=offs(j) and i<offs(j)+n)then k:=j; end if;
			end loop;
			if(k>=0)then
				if(mem(i)/=wbuf(k*n+i-offs(k)))then
					chk(false, name & " image byte " & integer'image(i) & " = " & integer'image(mem(i)) &
						", written " & integer'image(wbuf(k*n+i-offs(k))));
					return;
				end if;
			elsif(mem(i)/=mem0(i))then
				chk(false, name & " image byte " & integer'image(i) & " changed to " & integer'image(mem(i)) &
					" from " & integer'image(mem0(i)));
				return;
			end if;
		end loop;
		chk(true, "");
	end procedure;
	-- image offset of a sector's data: D88 walks the track's headers, XDF is 8 x 1024 per track
	impure function soff(c, h, r :integer) return integer is
	variable t, a, n, sz	:integer;
	begin
		t:=c*2+h;
		if(not ISD88)then
			return (t*8+r-1)*1024;
		end if;
		a:=mem(16#20#+4*t)+mem(16#21#+4*t)*256+mem(16#22#+4*t)*65536;
		n:=mem(a+4)+mem(a+5)*256;
		for k in 0 to n-1 loop
			sz:=mem(a+14)+mem(a+15)*256;
			if(mem(a+2)=r)then return a+16; end if;
			a:=a+16+sz;
		end loop;
		return -1;
	end function;
	-- CCITT CRC of the data field as the disk holds it: A1 A1 A1 (MFM), the mark, the data
	impure function dcrc(a, n, mark :integer) return std_logic_vector is
	variable crc	:std_logic_vector(15 downto 0)	:=x"ffff";
	variable d		:std_logic_vector(7 downto 0);
	begin
		for i in -4 to n-1 loop
			if(i<-1)then d:=x"a1"; elsif(i=-1)then d:=conv_std_logic_vector(mark, 8);
			else d:=conv_std_logic_vector(mem(a+i), 8); end if;
			for j in 7 downto 0 loop
				if((crc(15) xor d(j))='1')then crc:=(crc(14 downto 0) & '0') xor x"1021";
				else crc:=crc(14 downto 0) & '0'; end if;
			end loop;
		end loop;
		return crc;
	end function;
	-- a sector read past its stored data: data, the two CRC bytes, then gap bytes 0x4E
	procedure chkpast(name :string; a, sz, n, mark :integer) is
	variable crc	:std_logic_vector(15 downto 0);
	begin
		chkdata(name, a, sz);
		crc:=dcrc(a, sz, mark);
		chk(rbuf(sz)=conv_integer(crc(15 downto 8)) and rbuf(sz+1)=conv_integer(crc(7 downto 0)),
			name & " CRC bytes " & integer'image(rbuf(sz)) & " " & integer'image(rbuf(sz+1)) & ", expected " &
			integer'image(conv_integer(crc(15 downto 8))) & " " & integer'image(conv_integer(crc(7 downto 0))));
		for i in sz+2 to n-1 loop
			if(rbuf(i)/=16#4e#)then
				chk(false, name & " gap byte " & integer'image(i) & " = " & integer'image(rbuf(i)));
				return;
			end if;
		end loop;
		chk(true, "");
	end procedure;

	begin
		rstn<='0'; cyc(10); rstn<='1';
		wait until indisk(0)='1';
		logl("READY");
		cyc(100);
		wcmd(x"03"); wcmd(x"df"); wcmd(x"02");	-- SPECIFY: SRT=D, DMA mode
		recal;
		if(eq(SCEN, "d88_read"))then
			-- odd.d88: C0 H1 holds the odd track, C0 H0 a normal one
			readid(x"04");
			-- which ID passes first depends on the angle: at the real rotation only the track is checked
			if(real_s='1')then
				chkres("READID", (x"04", x"00", x"00", x"00", x"01"));
			else
				chkres("READID", (x"04", x"00", x"00", x"00", x"01", x"01", x"03"));
			end if;
			xfer("RD_R1_N3", x"46", x"04", x"00", x"01", x"01", x"03", x"01", 1024, '0');
			chkres("RD_R1_N3", (x"04", x"00", x"00", x"01", x"01", x"01", x"03"));
			chkdata("RD_R1_N3", soff(0, 1, 1), 1024);
			xfer("RD_R2_N1", x"46", x"04", x"00", x"01", x"02", x"01", x"02", 256, '0');
			chkres("RD_R2_N1", (x"04", x"00", x"00", x"01", x"01", x"01", x"01"));
			chkdata("RD_R2_N1", soff(0, 1, 2), 256);
			xfer("RD_DELETED_SK0", x"46", x"04", x"00", x"01", x"03", x"02", x"03", 512, '0');
			chkres("RD_DELETED_SK0", (x"04", x"00", x"40", x"01", x"01", x"01", x"02"));
			chkdata("RD_DELETED_SK0", soff(0, 1, 3), 512);
			-- SK=1 skips the deleted sector and keeps looking for R3: ND, CM (the mark was met), MD (as FDCs)
			xfer("RD_DELETED_SK1", x"66", x"04", x"00", x"01", x"03", x"02", x"03", 512, '0');
			chkres("RD_DELETED_SK1", (x"44", x"04", x"41"));
			xfer("RDDEL_R3", x"4c", x"04", x"00", x"01", x"03", x"02", x"03", 512, '0');
			chkres("RDDEL_R3", (x"04", x"00", x"00", x"01", x"01", x"01", x"02"));
			chkdata("RDDEL_R3", soff(0, 1, 3), 512);
			-- Read Deleted Data (SK=0) of a normal sector: CM set
			xfer("RDDEL_R2_NORMAL", x"4c", x"04", x"00", x"01", x"02", x"01", x"02", 256, '0');
			chkres("RDDEL_R2_NORMAL", (x"04", x"00", x"40", x"01", x"01", x"01", x"01"));
			chkdata("RDDEL_R2_NORMAL", soff(0, 1, 2), 256);
			xfer("RD_CRCDATA_R5", x"46", x"04", x"00", x"01", x"05", x"02", x"05", 512, '0');
			chkres("RD_CRCDATA_R5", (x"44", x"20", x"20", x"00", x"01", x"05", x"02"));
			chkdata("RD_CRCDATA_R5", soff(0, 1, 5), 512);
			xfer("RD_SIZE300_R6", x"46", x"04", x"00", x"01", x"06", x"02", x"06", 512, '0');
			chkres("RD_SIZE300_R6", (x"44", x"20", x"20", x"00", x"01", x"06", x"02"));
			chkdata("RD_SIZE300_R6", soff(0, 1, 6), 300);
			xfer("RD_IDCRC_R4", x"46", x"04", x"00", x"01", x"04", x"02", x"04", 512, '0');
			chkres("RD_IDCRC_R4", (x"44", x"20", x"00", x"00", x"01", x"04", x"02"));
			xfer("RD_R7", x"46", x"04", x"00", x"01", x"07", x"02", x"07", 512, '0');
			chkres("RD_R7", (x"04", x"00", x"00", x"01", x"01", x"01", x"02"));
			chkdata("RD_R7", soff(0, 1, 7), 512);
			xfer("RD_C0H0_R1_R2", x"46", x"00", x"00", x"00", x"01", x"03", x"02", 2048, '0');
			chkres("RD_C0H0_R1_R2", (x"00", x"00", x"00", x"01", x"00", x"01", x"03"));
			chkdata("RD_C0H0_R1_R2", soff(0, 0, 1), 1024);
			chkdata("RD_C0H0_R1_R2", soff(0, 0, 2), 1024, 1024);
			-- Read Diagnostic of the odd track, N=2: every sector from the index whatever its ID, size or CRC
			-- (datasheet: an ID or data CRC error is flagged and the read goes on)
			xfer("RDTRK_C0H1", x"42", x"04", x"00", x"01", x"01", x"02", x"09", 4608, '0');
			chk(moved=4608, "RDTRK_C0H1 moved " & integer'image(moved) & " bytes, expected 4608");
			-- ND (IDs with N/=2), DE (R4's ID CRC, R5's data CRC, the size mismatches), CM (R3, R9 deleted), DD;
			-- final sector = EOT: C+1, H, R=01, N
			chkres("RDTRK_C0H1", (x"04", x"24", x"60", x"01", x"01", x"01", x"02"));
			chkdata("RDTRK_C0H1", soff(0, 1, 1), 512, 0);
			chkdata("RDTRK_C0H1", soff(0, 1, 3), 512, 1024);
			chkdata("RDTRK_C0H1", soff(0, 1, 5), 512, 2048);
			chkdata("RDTRK_C0H1", soff(0, 1, 7), 512, 3072);
			-- on to R10, whose ID fails its CRC and holds C=05: DE, but no WC from an unreliable C
			xfer("RDTRK_C0H1_R10", x"42", x"04", x"00", x"01", x"01", x"02", x"0a", 5120, '0');
			chk(moved=5120, "RDTRK_C0H1_R10 moved " & integer'image(moved) & " bytes, expected 5120");
			chkres("RDTRK_C0H1_R10", (x"04", x"24", x"60", x"01", x"01", x"01", x"02"));
		elsif(eq(SCEN, "xdf_seek"))then
			seek(x"00", 2);
			readid(x"00");
			chkres("READID", (x"00", x"00", x"00", x"02", x"00", x"01", x"03"));
			-- past the image's 77 cylinders: PCN 80, no IDs
			seek(x"00", 80);
			readid(x"00");
			chkres("READID_C80", (x"40", x"01", x"00"));
			-- data commands there: no ID at all, MA (with ND, as the D88 path), and the image stays as it was
			xfer("RD_C80", x"46", x"00", x"50", x"00", x"01", x"03", x"01", 1024, '0');
			chkres("RD_C80", (x"40", x"05", x"00", x"50", x"00", x"01", x"03"));
			fill_xor;
			xfer("WR_C80", x"45", x"00", x"50", x"00", x"01", x"03", x"01", 1024, '1');
			chkres("WR_C80", (x"40", x"05", x"00", x"50", x"00", x"01", x"03"));
			chkimg("WR_C80", 0, 0);
		elsif(eq(SCEN, "xdf_read_mt"))then
			seek(x"00", 2);
			xfer("RD_C2H0_R1_R2", x"46", x"00", x"02", x"00", x"01", x"03", x"02", 2048, '0');
			chkres("RD_C2H0_R1_R2", (x"00", x"00", x"00", x"03", x"00", x"01", x"03"));
			chkdata("RD_C2H0_R1_R2", soff(2, 0, 1), 2048);
			xfer("RD_C2H0_R8_MT", x"c6", x"00", x"02", x"00", x"08", x"03", x"08", 2048, '0');
			chkres("RD_C2H0_R8_MT", (x"04", x"00", x"00", x"02", x"01", x"02", x"03"));
			chkdata("RD_C2H0_R8_MT", soff(2, 0, 8), 2048);
		elsif(eq(SCEN, "xdf_write"))then
			seek(x"00", 2);
			for i in 0 to 16383 loop wbuf(i):=(i*37+11) mod 256; end loop;
			xfer("WR_C2H1_R3", x"45", x"04", x"02", x"01", x"03", x"03", x"03", 1024, '1');
			chkres("WR_C2H1_R3", (x"04", x"00", x"00", x"03", x"01", x"01", x"03"));
			xfer("RD_C2H1_R3", x"46", x"04", x"02", x"01", x"03", x"03", x"03", 1024, '0');
			chkres("RD_C2H1_R3", (x"04", x"00", x"00", x"03", x"01", x"01", x"03"));
			chk_rbuf_wbuf("RD_C2H1_R3", 1024);
			chkimg("WR_C2H1_R3", soff(2, 1, 3), 1024);
			xfer("RD_R9_NODATA", x"46", x"00", x"02", x"00", x"09", x"03", x"09", 1024, '0');
			chkres("RD_R9_NODATA", (x"40", x"04", x"00", x"02", x"00", x"09", x"03"));
		elsif(eq(SCEN, "d88_stream"))then
			-- a game loading: whole cylinders in turn (MT, both heads), the time each takes
			-- at 3 ms per SD read a cylinder took ~1,500 ms (a lost turn per sector); a drive turn is 83 ms here
			for c in 3 to 4 loop
				seek(x"00", c);
				t_cyl:=now;
				xfer("STREAM", x"c6", x"00", conv_std_logic_vector(c, 8), x"00", x"01", x"03", x"08", 16384, '0');
				chk(moved=16384, "STREAM moved " & integer'image(moved));
				-- two 167 ms turns at the real speed: the margin there is one more turn, far below a lost turn per sector
				chk((real_s='0' and now-t_cyl < 600 ms) or (real_s='1' and now-t_cyl < 800 ms),
					"STREAM cylinder " & integer'image(c) & " took " & time'image(now-t_cyl));
			end loop;
		elsif(pre(SCEN, "d88_rotation"))then
			-- one turn: the same sector read twice ends one rotation apart. 2HD: 10,416 bytes of 16 us at the real
			-- drive's 360 rpm (upstream FDC_timing BR_360_H), half of that with d88_real off
			xfer("ROT_R1_A", x"46", x"00", x"00", x"00", x"01", x"03", x"01", 1024, '0');
			t_cyl:=now;
			xfer("ROT_R1_B", x"46", x"00", x"00", x"00", x"01", x"03", x"01", 1024, '0');
			chk(moved=1024, "ROT moved " & integer'image(moved));
			if(real_s='1')then
				chk(abs(now-t_cyl-166656 us) < 500 us, "ROT real turn " & time'image(now-t_cyl));
			else
				chk(abs(now-t_cyl-83328 us) < 500 us, "ROT fast turn " & time'image(now-t_cyl));
			end if;
		elsif(eq(SCEN, "d88_read_mt"))then
			-- MT from head 0: on at head 1 R=1 to EOT (datasheet result-ID table for each end)
			seek(x"00", 2);
			xfer("MT_TO_H1_EOT", x"c6", x"00", x"02", x"00", x"07", x"03", x"08", 10240, '0');
			chkres("MT_TO_H1_EOT", (x"04", x"00", x"00", x"03", x"00", x"01", x"03"));
			chk(moved=10240, "MT_TO_H1_EOT moved " & integer'image(moved));
			chkdata("MT_TO_H1_EOT", soff(2, 0, 7), 1024);
			chkdata("MT_TO_H1_EOT", soff(2, 0, 8), 1024, 1024);
			for r in 1 to 8 loop
				chkdata("MT_TO_H1_EOT", soff(2, 1, r), 1024, 2048+(r-1)*1024);
			end loop;
			xfer("MT_TC_H1_R2", x"c6", x"00", x"02", x"00", x"07", x"03", x"08", 4096, '0');
			chkres("MT_TC_H1_R2", (x"04", x"00", x"00", x"02", x"01", x"03", x"03"));
			chkdata("MT_TC_H1_R2", soff(2, 1, 1), 1024, 2048);
			chkdata("MT_TC_H1_R2", soff(2, 1, 2), 1024, 3072);
			xfer("MT_TC_H0_EOT", x"c6", x"00", x"02", x"00", x"07", x"03", x"08", 2048, '0');
			chkres("MT_TC_H0_EOT", (x"00", x"00", x"00", x"02", x"01", x"01", x"03"));
		elsif(eq(SCEN, "d88_write_mt"))then
			-- MT write from head 0 R7: on at head 1 R=1 to EOT; both heads' EOT sectors and the image checked
			seek(x"00", 2);
			for i in 0 to 16383 loop wbuf(i):=(i*37+11+i/1024) mod 256; end loop;
			xfer("WR_MT_TO_H1_EOT", x"c5", x"00", x"02", x"00", x"07", x"03", x"08", 10240, '1');
			chkres("WR_MT_TO_H1_EOT", (x"04", x"00", x"00", x"03", x"00", x"01", x"03"));
			chk(moved=10240, "WR_MT_TO_H1_EOT moved " & integer'image(moved));
			chkimg_secs("WR_MT_TO_H1_EOT", (soff(2, 0, 7), soff(2, 0, 8), soff(2, 1, 1), soff(2, 1, 2), soff(2, 1, 3),
				soff(2, 1, 4), soff(2, 1, 5), soff(2, 1, 6), soff(2, 1, 7), soff(2, 1, 8)), 1024);
			xfer("RD_MT_BACK", x"c6", x"00", x"02", x"00", x"07", x"03", x"08", 10240, '0');
			chkres("RD_MT_BACK", (x"04", x"00", x"00", x"03", x"00", x"01", x"03"));
			chk_rbuf_wbuf("RD_MT_BACK", 10240);
			-- head 0's EOT sector and head 1's EOT sector read alone: data and a clean result
			xfer("RD_H0_EOT", x"46", x"00", x"02", x"00", x"08", x"03", x"08", 1024, '0');
			chkres("RD_H0_EOT", (x"00", x"00", x"00", x"03", x"00", x"01", x"03"));
			for i in 0 to 1023 loop
				if(rbuf(i)/=wbuf(1024+i))then chk(false, "RD_H0_EOT data byte " & integer'image(i)); exit; end if;
			end loop;
			xfer("RD_H1_EOT", x"46", x"04", x"02", x"01", x"08", x"03", x"08", 1024, '0');
			chkres("RD_H1_EOT", (x"04", x"00", x"00", x"03", x"01", x"01", x"03"));
			for i in 0 to 1023 loop
				if(rbuf(i)/=wbuf(9216+i))then chk(false, "RD_H1_EOT data byte " & integer'image(i)); exit; end if;
			end loop;
			-- TC at head 0's EOT: datasheet table (MT, final sector = EOT on head 0): C, H=1, R=01
			for i in 0 to 2047 loop wbuf(i):=(i*13+5) mod 256; end loop;
			xfer("WR_MT_TC_H0_EOT", x"c5", x"00", x"02", x"00", x"07", x"03", x"08", 2048, '1');
			chkres("WR_MT_TC_H0_EOT", (x"00", x"00", x"00", x"02", x"01", x"01", x"03"));
			xfer("RD_H0_R7_R8", x"46", x"00", x"02", x"00", x"07", x"03", x"08", 2048, '0');
			chk_rbuf_wbuf("RD_H0_R7_R8", 2048);
			-- head 1 R1 keeps the first write
			a:=soff(2, 1, 1);
			for i in 0 to 1023 loop
				if(mem(a+i)/=((2048+i)*37+11+2) mod 256)then
					chk(false, "WR_MT_TC_H0_EOT touched head 1 R1, byte " & integer'image(i)); exit;
				end if;
			end loop;
		elsif(eq(SCEN, "d88_write_readback"))then
			seek(x"00", 2);
			fill_xor;
			xfer("WR_C2H0_R3", x"45", x"00", x"02", x"00", x"03", x"03", x"03", 1024, '1');
			chkres("WR_C2H0_R3", (x"00", x"00", x"00"));
			xfer("RD_C2H0_R3", x"46", x"00", x"02", x"00", x"03", x"03", x"03", 1024, '0');
			chkres("RD_C2H0_R3", (x"00", x"00", x"00"));
			chk_rbuf_wbuf("RD_C2H0_R3", 1024);
			chkimg("WR_C2H0_R3", soff(2, 0, 3), 1024);
			-- R3 rewritten deleted: a Read Data (SK=0) of R2..R4 reads all three and reports CM, which
			-- the later normal R4 must not clear
			xfer("WRDEL_C2H0_R3", x"49", x"00", x"02", x"00", x"03", x"03", x"03", 1024, '1');
			chkres("WRDEL_C2H0_R3", (x"00", x"00", x"00"));
			xfer("RD_C2H0_R2_R4", x"46", x"00", x"02", x"00", x"02", x"03", x"04", 3072, '0');
			chkres("RD_C2H0_R2_R4", (x"00", x"00", x"40", x"03", x"00", x"01", x"03"));
			chk(moved=3072, "RD_C2H0_R2_R4 moved " & integer'image(moved));
			chk_rbuf_wbuf_at(1024);
			-- D88 header of the rewritten sector (written back by now): deleted mark 0x10 and status 0x10 (deleted data), data written
			a:=soff(2, 0, 3);
			chk(mem(a-9)=16#10#, "WRDEL_C2H0_R3 header deleted mark " & integer'image(mem(a-9)));
			chk(mem(a-8)=16#10#, "WRDEL_C2H0_R3 header status " & integer'image(mem(a-8)));
			for i in 0 to 1023 loop
				if(mem(a+i)/=wbuf(i))then
					chk(false, "WRDEL_C2H0_R3 image byte " & integer'image(i)); exit;
				end if;
			end loop;
		elsif(eq(SCEN, "d88_flags_survive"))then
			seek(x"00", 5);
			fill_xor;
			xfer("WR_C5H0_R2", x"45", x"00", x"05", x"00", x"02", x"01", x"02", 256, '1');
			chkres("WR_C5H0_R2", (x"00", x"00", x"00"));
			xfer("RD_R5_DELETED", x"46", x"00", x"05", x"00", x"05", x"03", x"05", 1024, '0');
			chkst2("RD_R5_DELETED", 6);
			xfer("RD_R6_CRC", x"46", x"00", x"05", x"00", x"06", x"03", x"06", 1024, '0');
			chkres("RD_R6_CRC", (x"40", x"20", x"20"));
			a:=soff(5, 0, 5)-16;
			b:=soff(5, 0, 6)-16;
			for i in 0 to 15 loop
				chk(mem(a+i)=mem0(a+i), "R5 header byte " & integer'image(i) & " changed");
				chk(mem(b+i)=mem0(b+i), "R6 header byte " & integer'image(i) & " changed");
			end loop;
			chkimg("WR_C5H0_R2", soff(5, 0, 2), 256);
		elsif(eq(SCEN, "ro_write"))then
			seek(x"00", 2);
			fill_xor;
			xfer("WR_RO", x"45", x"00", x"02", x"00", x"03", x"03", x"03", 1024, '1');
			chkres("WR_RO", (x"40", x"02"));
			chk(not wr_seen, "mist_wr rose");
		elsif(eq(SCEN, "d88_header_wp"))then
			-- the D88 header's protect byte alone (mist_readonly=0): NW, nothing written, reads work
			seek(x"00", 2);
			fill_xor;
			xfer("WR_HDR_WP", x"45", x"00", x"02", x"00", x"03", x"03", x"03", 1024, '1');
			chkres("WR_HDR_WP", (x"40", x"02", x"00"));
			chk(moved=0, "WR_HDR_WP moved " & integer'image(moved));
			chk(not wr_seen, "mist_wr rose");
			wcmd(x"04"); wcmd(x"00"); rres("SDS_HDR_WP");
			chk(resn=1 and res(0)(6)='1', "SDS_HDR_WP: ST3 WP clear, ST3=" & hx(res(0)));
			xfer("RD_HDR_WP", x"46", x"00", x"02", x"00", x"03", x"03", x"03", 1024, '0');
			chkres("RD_HDR_WP", (x"00", x"00", x"00", x"03", x"00", x"01", x"03"));
			chkdata("RD_HDR_WP", soff(2, 0, 3), 1024);
		elsif(eq(SCEN, "read_track"))then
			-- R=3 is ignored: the data starts with the first sector after the index
			seek(x"00", 5);
			xfer("RDTRK_C5H0", x"42", x"00", x"05", x"00", x"03", x"01", x"04", 1024, '0');
			-- datasheet: ND when a sector's ID does not compare with the IDR (R=3 against R=1); it reads on
			chkres("RDTRK_C5H0", (x"00", x"04", x"00", x"06", x"00", x"01", x"01"));
			for r in 1 to 4 loop
				for i in 0 to 255 loop
					if(rbuf((r-1)*256+i)/=mem(soff(5, 0, r)+i))then
						chk(false, "RDTRK sector " & integer'image(r) & " byte " & integer'image(i));
						exit;
					end if;
				end loop;
			end loop;
			-- R=7 matches no ID before the seventh: still EOT=8 sectors from the index (ND flagged)
			seek(x"00", 2);
			xfer("RDTRK_C2H0_R7", x"42", x"00", x"02", x"00", x"07", x"03", x"08", 8192, '0');
			chk(moved=8192, "RDTRK_C2H0_R7 moved " & integer'image(moved) & " bytes, expected 8192");
			-- ND (no ID compares with R=7, 8, ...), final sector = EOT: C+1, H, R=01, N
			chkres("RDTRK_C2H0_R7", (x"00", x"04", x"00", x"03", x"00", x"01", x"03"));
			for r in 1 to 8 loop
				chkdata("RDTRK_C2H0_R7", soff(2, 0, r), 1024, (r-1)*1024);
			end loop;
			-- a previous MT command must not change Read Diagnostic's result ID (it has no MT bit):
			-- final sector = EOT gives C+1, H unchanged, R=01 on either head
			xfer("RD_MT_BEFORE_H1", x"c6", x"00", x"02", x"00", x"07", x"03", x"08", 10240, '0');
			xfer("RDTRK_C2H1_AFTER_MT", x"42", x"04", x"02", x"01", x"01", x"03", x"08", 8192, '0');
			chkres("RDTRK_C2H1_AFTER_MT", (x"04", x"00", x"00", x"03", x"01", x"01", x"03"));
			for r in 1 to 8 loop
				chkdata("RDTRK_C2H1_AFTER_MT", soff(2, 1, r), 1024, (r-1)*1024);
			end loop;
			xfer("RD_MT_BEFORE_H0", x"c6", x"00", x"02", x"00", x"07", x"03", x"08", 10240, '0');
			xfer("RDTRK_C2H0_AFTER_MT", x"42", x"00", x"02", x"00", x"01", x"03", x"08", 8192, '0');
			chkres("RDTRK_C2H0_AFTER_MT", (x"00", x"00", x"00", x"03", x"00", x"01", x"03"));
			-- IDs that differ in C or H are still read, in physical order, with ND (and WC for the C)
			seek(x"04", 10);
			for r in 1 to 8 loop
				wbuf((r-1)*4):=10; wbuf((r-1)*4+1):=1; wbuf((r-1)*4+2):=r; wbuf((r-1)*4+3):=3;
			end loop;
			wbuf(2*4):=12;		-- sector 3: C=0C (not the result's C+1)
			wbuf(4*4+1):=0;		-- sector 5: H=0
			wbuf(6*4):=16#ff#;	-- sector 7: C=FF (BC)
			cmd("FMT_C10H1_MIXED", (x"4d", x"04", x"03", x"08", x"74", x"e5"), 32, '1');
			chkres("FMT_C10H1_MIXED", (x"04", x"00", x"00"));
			xfer("RDTRK_C10H1_MIXED", x"42", x"04", x"0a", x"01", x"01", x"03", x"08", 8192, '0');
			chk(moved=8192, "RDTRK_C10H1_MIXED moved " & integer'image(moved) & " bytes, expected 8192");
			chkres("RDTRK_C10H1_MIXED", (x"04", x"04", x"12", x"0b", x"01", x"01", x"03"));
			for i in 0 to 8191 loop
				if(rbuf(i)/=16#e5#)then chk(false, "RDTRK_C10H1_MIXED data byte " & integer'image(i)); exit; end if;
			end loop;
		elsif(eq(SCEN, "scan_equal"))then
			seek(x"00", 2);
			a:=soff(2, 0, 4);
			for i in 0 to 1023 loop wbuf(i):=mem(a+i); end loop;
			xfer("SCAN_HIT", x"51", x"00", x"02", x"00", x"04", x"03", x"04", 1024, '1', x"01");
			chkst2("SCAN_HIT", 3);
			chkres("SCAN_HIT", (x"00", x"00", x"08", x"03", x"00", x"01", x"03"));
			wbuf(700):=(wbuf(700)+1) mod 256;
			xfer("SCAN_MISS", x"51", x"00", x"02", x"00", x"04", x"03", x"04", 1024, '1', x"01");
			chkst2("SCAN_MISS", 2);
			-- not satisfied at EOT: SN, IC=00, the final-sector ID (C+1, R=01), the whole sector compared
			chkres("SCAN_MISS", (x"00", x"00", x"04", x"03", x"00", x"01", x"03"));
			chk(moved=1024, "SCAN_MISS moved " & integer'image(moved));
		elsif(eq(SCEN, "format_track"))then
			-- new IDs R=0x11..0x18 replace the old R=1..8, so the headers must really be rewritten
			seek(x"04", 10);
			for r in 1 to 8 loop
				wbuf((r-1)*4):=10; wbuf((r-1)*4+1):=1; wbuf((r-1)*4+2):=16+r; wbuf((r-1)*4+3):=3;
			end loop;
			cmd("FMT_C10H1", (x"4d", x"04", x"03", x"08", x"74", x"e5"), 32, '1');
			chkres("FMT_C10H1", (x"04", x"00", x"00"));
			xfer("RD_C10H1_R11_R18", x"46", x"04", x"0a", x"01", x"11", x"03", x"18", 8192, '0');
			chkres("RD_C10H1_R11_R18", (x"04", x"00", x"00"));
			for i in 0 to 8191 loop
				if(rbuf(i)/=16#e5#)then
					chk(false, "formatted data byte " & integer'image(i) & " = " & integer'image(rbuf(i)));
					exit;
				end if;
			end loop;
			for r in 1 to 8 loop
				a:=soff(10, 1, 16+r);
				chk(a>=16 and mem(a-16)=10 and mem(a-15)=1 and mem(a-13)=3 and mem(a-2)=0 and mem(a-1)=4,
					"track table entry for R=" & integer'image(16+r));
				chk(soff(10, 1, r)=-1, "old R=" & integer'image(r) & " still in the image");
			end loop;
			xfer("RD_OLD_R1", x"46", x"04", x"0a", x"01", x"01", x"03", x"01", 1024, '0');
			chk(resn>=2 and res(0)(7 downto 6)="01" and res(1)(2)='1', "RD_OLD_R1 not a no-data result: " & hx(res(0)) & " " & hx(res(1)));
		elsif(eq(SCEN, "wrong_cyl"))then
			-- datasheet ST2: WC with ND when C on the medium differs from the IDR's, BC when that C is FF
			seek(x"00", 2);
			xfer("RD_C2H0_R9", x"46", x"00", x"02", x"00", x"09", x"03", x"09", 1024, '0');
			chkres("RD_C2H0_R9", (x"40", x"04", x"00", x"02", x"00", x"09", x"03"));
			xfer("RD_C3_ON_C2", x"46", x"00", x"03", x"00", x"01", x"03", x"01", 1024, '0');
			chkres("RD_C3_ON_C2", (x"40", x"04", x"10", x"03", x"00", x"01", x"03"));
			xfer("RD_C2_AFTER_WC", x"46", x"00", x"02", x"00", x"01", x"03", x"01", 1024, '0');
			chkres("RD_C2_AFTER_WC", (x"00", x"00", x"00", x"03", x"00", x"01", x"03"));
			chkdata("RD_C2_AFTER_WC", soff(2, 0, 1), 1024);
			-- C10 H1 formatted with C=FF in every ID
			seek(x"04", 10);
			for r in 1 to 8 loop
				wbuf((r-1)*4):=16#ff#; wbuf((r-1)*4+1):=1; wbuf((r-1)*4+2):=16+r; wbuf((r-1)*4+3):=3;
			end loop;
			cmd("FMT_C10H1_CFF", (x"4d", x"04", x"03", x"08", x"74", x"e5"), 32, '1');
			chkres("FMT_C10H1_CFF", (x"04", x"00", x"00"));
			xfer("WRDEL_C10_ON_CFF", x"49", x"04", x"0a", x"01", x"11", x"03", x"11", 1024, '1');
			chkres("WRDEL_C10_ON_CFF", (x"44", x"04", x"12", x"0a", x"01", x"11", x"03"));
			xfer("RD_C10_ON_CFF", x"46", x"04", x"0a", x"01", x"12", x"03", x"12", 1024, '0');
			chkres("RD_C10_ON_CFF", (x"44", x"04", x"12", x"0a", x"01", x"12", x"03"));
			-- C=FF in the command register (Read ID, Read Data with C=FF): the full 0-255 range of the ID field
			readid(x"04");
			chkres("READID_CFF", (x"04", x"00", x"00", x"ff", x"01"));
			chk(resn=7 and res(6)=x"03", "READID_CFF N");
			xfer("RD_CFF_R13", x"46", x"04", x"ff", x"01", x"13", x"03", x"13", 1024, '0');
			chkres("RD_CFF_R13", (x"04", x"00", x"00", x"00", x"01", x"01", x"03"));
			for i in 0 to 1023 loop
				if(rbuf(i)/=16#e5#)then chk(false, "RD_CFF_R13 data byte " & integer'image(i)); exit; end if;
			end loop;
			-- the head stayed on cylinder 10
			readid(x"04");
			chkres("READID_CFF_AGAIN", (x"04", x"00", x"00", x"ff", x"01"));
			-- datasheet: PCN is the seek's NCN over 0-255; past the image a track has no IDs (MA)
			seek(x"00", 90);
			readid(x"00");
			chkres("READID_C90", (x"40", x"01", x"00"));
			seek(x"00", 255);
			readid(x"00");
			chkres("READID_C255", (x"40", x"01", x"00"));
			-- Recalibrate from there: PCN 0, cylinder 0 read cleanly
			recal;
			readid(x"00");
			chkres("READID_C0_AFTER_RECAL", (x"00", x"00", x"00", x"00", x"00"));
			seek(x"00", 2);
			xfer("RD_C2H0_R1_BACK", x"46", x"00", x"02", x"00", x"01", x"03", x"01", 1024, '0');
			chkres("RD_C2H0_R1_BACK", (x"00", x"00", x"00", x"03", x"00", x"01", x"03"));
			chkdata("RD_C2H0_R1_BACK", soff(2, 0, 1), 1024);
		elsif(eq(SCEN, "fdc_reset"))then
			-- the 68000 RESET resets the controller only (upstream: FDCs / fdc_mister on srstn); the mounted
			-- disk (dem_rstn side) stays readable without a remount
			seek(x"00", 2);
			xfer("RD_C2H0_R1", x"46", x"00", x"02", x"00", x"01", x"03", x"01", 1024, '0');
			chkdata("RD_C2H0_R1", soff(2, 0, 1), 1024);
			-- reset in the middle of a multi-sector read
			dma_total<=8192; dma_wr<='0';
			wait until rising_edge(clk);
			dma_en<='1';
			logl("CMD RD_C2H0_R1_R8 (reset in the execution phase)");
			cbv:=(x"46", x"00", x"02", x"00", x"01", x"03", x"08", x"1b", x"ff");
			for i in cbv'range loop wcmd(cbv(i)); end loop;
			for i in 1 to 400 loop
				exit when dma_n>=1500;
				wait for 1 ms;
			end loop;
			chk(dma_n>0 and dma_n<8192, "RESET_IN_EXEC: the read had not started, moved " & integer'image(dma_n));
			frstn<='0'; cyc(10); frstn<='1';
			cyc(10);
			dma_en<='0';
			msr(m);
			chk(m=x"80", "RESET_IN_EXEC: MSR " & hx(m) & " after the reset, expected 80");
			chk(INTn='1', "RESET_IN_EXEC: interrupt pending after the reset");
			chk(indisk(0)='1', "RESET_IN_EXEC: the FDC reset dropped the disk");
			wcmd(x"08"); rres("SIS_AFTER_RESET");
			chkres("SIS_AFTER_RESET", (0=>x"80"));
			wcmd(x"03"); wcmd(x"df"); wcmd(x"02");
			recal;
			seek(x"00", 2);
			xfer("RD_C2H0_R1_AGAIN", x"46", x"00", x"02", x"00", x"01", x"03", x"01", 1024, '0');
			chkres("RD_C2H0_R1_AGAIN", (x"00", x"00", x"00", x"03", x"00", x"01", x"03"));
			chkdata("RD_C2H0_R1_AGAIN", soff(2, 0, 1), 1024);
			-- a media reset (dem_rstn) is what forgets the disk
			chk(indisk(0)='1', "disk gone after the FDC reset");
		elsif(eq(SCEN, "media_reset"))then
			-- dem_rstn alone: the disk is forgotten (not ready at once), then found again from the still
			-- mounted image (mist_mounted stays high), as upstream's diskemu on dem_rstn
			seek(x"00", 2);
			xfer("RD_C2H0_R1", x"46", x"00", x"02", x"00", x"01", x"03", x"01", 1024, '0');
			chkdata("RD_C2H0_R1", soff(2, 0, 1), 1024);
			mrstn<='0'; cyc(10); mrstn<='1';
			cyc(10);
			chk(indisk(0)='0', "MEDIA_RESET: the disk is still in after dem_rstn");
			xfer("RD_FORGOTTEN", x"46", x"00", x"02", x"00", x"01", x"03", x"01", 1024, '0');
			chkres("RD_FORGOTTEN", (x"c8", x"00", x"00"));
			wait until indisk(0)='1' for 1000 ms;
			chk(indisk(0)='1', "MEDIA_RESET: the mounted image was not found again");
			xfer("RD_REMOUNTED", x"46", x"00", x"02", x"00", x"01", x"03", x"01", 1024, '0');
			chkres("RD_REMOUNTED", (x"00", x"00", x"00", x"03", x"00", x"01", x"03"));
			chkdata("RD_REMOUNTED", soff(2, 0, 1), 1024);
		elsif(eq(SCEN, "force_ready"))then
			-- OPM CT2 forces READY (upstream FDC_READYm<=FDC_READYn and not opm_ct2): ST3 RY, ST0 NR, seeks
			motor<='0';
			cyc(10);
			wcmd(x"04"); wcmd(x"00"); rres("SDS_MOTOR_OFF");
			chk(resn=1 and res(0)(5)='0', "SDS_MOTOR_OFF: ST3 RY set, ST3=" & hx(res(0)));
			xfer("RD_NOT_READY", x"46", x"00", x"00", x"00", x"01", x"03", x"01", 1024, '0');
			chkres("RD_NOT_READY", (x"c8", x"00", x"00"));
			ct2<='1';
			cyc(10);
			wcmd(x"04"); wcmd(x"00"); rres("SDS_CT2_ON");
			chk(resn=1 and res(0)(5)='1', "SDS_CT2_ON: ST3 RY clear, ST3=" & hx(res(0)));
			seek(x"00", 2);
			-- drive 1 holds no disk: not ready, unless CT2 forces it
			wcmd(x"04"); wcmd(x"01"); rres("SDS_D1_CT2_ON");
			chk(resn=1 and res(0)(5)='1' and res(0)(1 downto 0)="01", "SDS_D1_CT2_ON: ST3=" & hx(res(0)));
			logl("CMD SEEK_D1_CT2");
			wcmd(x"0f"); wcmd(x"01"); wcmd(x"03"); wint; wcmd(x"08"); rres("SIS_D1_CT2");
			chkres("SIS_D1_CT2", (x"21", x"03"));
			ct2<='0';
			cyc(10);
			wcmd(x"04"); wcmd(x"00"); rres("SDS_CT2_OFF");
			chk(resn=1 and res(0)(5)='0', "SDS_CT2_OFF: ST3 RY set, ST3=" & hx(res(0)));
			xfer("RD_NOT_READY_AGAIN", x"46", x"00", x"02", x"00", x"01", x"03", x"01", 1024, '0');
			chkres("RD_NOT_READY_AGAIN", (x"c8", x"00", x"00"));
			motor<='1';
			cyc(10);
			xfer("RD_C2H0_R1", x"46", x"00", x"02", x"00", x"01", x"03", x"01", 1024, '0');
			chkres("RD_C2H0_R1", (x"00", x"00", x"00", x"03", x"00", x"01", x"03"));
			chkdata("RD_C2H0_R1", soff(2, 0, 1), 1024);
		elsif(eq(SCEN, "sync_after_quiet") or eq(SCEN, "xdf_sync_after_quiet"))then
			-- a Write Data cut short by a controller reset (TC never comes): the FDC gives no sync, so the dirty
			-- window is written back after 0.1 s with no image request, and only then
			seek(x"00", 2);
			fill_xor;
			dma_total<=8192; dma_wr<='1';
			wait until rising_edge(clk);
			dma_en<='1';
			logl("CMD WR_C2H0_R1_R8 (reset in the execution phase)");
			cbv:=(x"45", x"00", x"02", x"00", x"01", x"03", x"08", x"1b", x"ff");
			for i in cbv'range loop wcmd(cbv(i)); end loop;
			-- 1300 bytes stored (R1 and 276 bytes of R2): the FDC takes a byte two clocks after its strobe ends,
			-- the next DMA strobe comes 200 ns later at the earliest; the reset falls between them
			wait until dma_n=1300;
			cyc(4);
			frstn<='0'; cyc(10); frstn<='1';
			dma_en<='0';
			t0:=now;
			nw:=nwr;
			cyc(10);
			chk(dirty='1', "CUT_WRITE: window not dirty after the cut write");
			wait for 99 ms;
			chk(dirty='1' and nwr=nw, "CUT_WRITE: written back before 0.1 s, at " & integer'image((now-t0)/1 us) & " us");
			wait until nwr/=nw for 2 ms;
			chk(nwr=nw+1 and now-t0>99.5 ms and now-t0<100.5 ms,
				"CUT_WRITE: write-backs " & integer'image(nwr-nw) & " at " & integer'image((now-t0)/1 us) & " us, expected 1 at 0.1 s");
			wait until dirty='0' for 1 ms;
			chk(dirty='0', "CUT_WRITE: still dirty after the quiet write-back");
			-- the image: R1 written, R2's first 276 bytes written, the rest of R2 as it was
			a:=soff(2, 0, 2);
			for i in 276 to 1023 loop wbuf(1024+i):=mem0(a+i); end loop;
			chkimg_secs("CUT_WRITE", (soff(2, 0, 1), a), 1024);
			wait for 300 ms;
			chk(nwr=nw+1, "CUT_WRITE: " & integer'image(nwr-nw) & " write-backs of a clean window");
			-- a normal write command: its window written back at the command's end, no write-back later
			wcmd(x"08"); rres("SIS_AFTER_RESET");
			wcmd(x"03"); wcmd(x"df"); wcmd(x"02");
			recal;
			seek(x"00", 2);
			for i in 0 to 1023 loop wbuf(i):=(i*37+11) mod 256; end loop;
			xfer("WR_C2H0_R5", x"45", x"00", x"02", x"00", x"05", x"03", x"05", 1024, '1');
			chkres("WR_C2H0_R5", (x"00", x"00", x"00"));
			t0:=now;
			wait until dirty='0' for 1 ms;
			chk(dirty='0', "WR_C2H0_R5: window not written back at the command's end");
			a:=soff(2, 0, 5);
			b:=-1;
			for i in 0 to 1023 loop
				if(mem(a+i)/=wbuf(i))then b:=i; exit; end if;
			end loop;
			chk(b<0, "WR_C2H0_R5 image byte " & integer'image(b));
			nw:=nwr;
			wait for 300 ms;
			chk(nwr=nw, "WR_C2H0_R5: " & integer'image(nwr-nw) & " write-backs after the command's end");
		elsif(eq(SCEN, "read_past_data"))then
			-- odd.d88 C0 H1: R8 ID N=2 holds 256 bytes, R9 the same with a deleted mark
			xfer("RD_R8_N2", x"46", x"04", x"00", x"01", x"08", x"02", x"08", 512, '0');
			chkpast("RD_R8_N2", soff(0, 1, 8), 256, 512, 16#fb#);
			xfer("RDDEL_R9_N2", x"4c", x"04", x"00", x"01", x"09", x"02", x"09", 512, '0');
			chkpast("RDDEL_R9_N2", soff(0, 1, 9), 256, 512, 16#f8#);
		else
			chk(false, "unknown scenario " & SCEN);
		end if;
		logl("END");
		say("CHECKS " & integer'image(nchk));
		if(failed)then say("FAIL"); else say("PASS"); end if;
		done<=true;
		wait;
	end process;
end sim;
