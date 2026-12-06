-- SPDX-License-Identifier: GPL-3.0-or-later
-- Floppy lockstep: one seeded command stream drives fdu (SIDE=0) or upstream's bit-level path
-- (SIDE=1: FDCs + diskemu + FDtiming wired as X68K_top wires them, with behavioural models of the
-- SDRAM ports memcont serves: the fde track RAM and the fec block port). Both mount test.d88 on
-- drive 0 and a second copy on drive 1 through a model of MiSTer's sd_* interface. The two sides
-- are two simulations of the same stream (they never wait for each other; each waits for its own
-- interrupt): ls<SIDE>.log is the host-visible transcript, one line per command (command bytes,
-- interrupt, result bytes, DMA byte count and every byte read), img<SIDE>_<unit>.txt the images
-- after the side wrote them back. run_lockstep.sh runs both and compares them.
LIBRARY IEEE;
USE IEEE.STD_LOGIC_1164.ALL;
USE IEEE.STD_LOGIC_ARITH.ALL;
USE IEEE.STD_LOGIC_UNSIGNED.ALL;
USE IEEE.MATH_REAL.ALL;
USE STD.TEXTIO.ALL;

entity tb_lockstep is
generic(
	SEED	:integer	:=1;
	NCMD	:integer	:=100;
	SIDE	:integer	:=0;	-- 0: fdu, 1: upstream
	MTPCT	:integer	:=20;	-- percent of read/write transfers with MT (seeds weighted to MT raise it)
	ERRPCT	:integer	:=0;	-- error-weighted seeds: percent of seeks to C5 H0, of transfers aimed at its
							-- deleted / CRC-error sectors, and of reads given one sector more than they move (EN)
	ROMASK	:integer	:=0		-- write-protected drives (bit 0: drive 0, bit 1: drive 1)
);
end tb_lockstep;

architecture sim of tb_lockstep is
constant	TCLK	:time		:=25 ns;
constant	TMO		:time		:=3000 ms;		-- per command: a side that takes longer is hung
-- The host's interrupt latency: from the FDC's interrupt to its first bus cycle. FDCs raises the
-- interrupt of a write one byte time (16 us in MFM 2HD) before its write gate goes off, and FDemu
-- addresses the track RAM with the drive and head selects as they are: a host that reads the result
-- and selects another drive or head inside that byte sends the last gap byte to the other track. A
-- 10 MHz 68000 needs 4.4 us for the exception alone and more than 16 us to read seven result
-- bytes; this bench's bus cycles are 300 ns back to back, so it holds off here instead.
constant	THOST	:time		:=100 us;
constant	ISZ		:integer	:=2**21;
constant	BSZ		:integer	:=65536;
type img_t is array(0 to 4*ISZ-1) of integer range 0 to 255;
shared variable img		:img_t;			-- (side*2+unit)*ISZ: the images each side serves
shared variable ilen	:integer	:=0;
type ram_t is array(0 to 2**23-1) of integer range 0 to 65535;
shared variable fram	:ram_t;			-- upstream's track RAM (SDRAM)
type bool_a is array(0 to 1) of boolean;
signal	clk		:std_logic	:='0';
signal	rstn	:std_logic	:='0';
signal	sys_ce	:std_logic	:='0';
signal	fin		:bool_a		:=(false, false);
signal	hms, bsft	:std_logic;
signal	int0, int1	:integer range 0 to 160;

function hx(v :integer) return string is
constant h	:string(1 to 16)	:="0123456789ABCDEF";
begin
	return h(v/16+1) & h(v mod 16+1);
end function;


begin
	clk<=not clk after TCLK/2;
	-- 10 MHz system clock enable from the 40 MHz clock, as X68000.sv's div_sys
	process(clk)
	variable d	:integer	:=0;
	begin
		if rising_edge(clk) then
			d:=(d+1) mod 4;
			if(d=3)then sys_ce<='1'; else sys_ce<='0'; end if;
		end if;
	end process;
	-- drive timing as X68K_top: 2HD at its reset state (FD_HDn='1'), 0.5 ms head-move shifts
	ft: entity work.FDtiming generic map(40000) port map(
		drv0sel=>'0', drv1sel=>'0', drv0sele=>'0', drv1sele=>'0',
		drv0hd=>'1', drv0hdi=>'1', drv1hd=>'1', drv1hdi=>'1', drv0hds=>open, drv1hds=>open,
		drv0int=>int0, drv1int=>int1, hmssft=>hms, clk=>clk, ce=>'1', rstn=>rstn);
	-- fdu's 62 kHz byte shift (only used with txwait)
	process begin
		wait for 16 us; wait until rising_edge(clk); bsft<='1'; wait until rising_edge(clk); bsft<='0';
	end process;

	process
	file f	:text;
	variable l	:line;
	variable v	:integer;
	begin
		file_open(f, "test.d88.txt", read_mode);
		readline(f, l); read(l, ilen);
		for i in 0 to ilen-1 loop
			readline(f, l); read(l, v);
			img((SIDE*2)*ISZ+i):=v; img((SIDE*2+1)*ISZ+i):=v;
		end loop;
		file_close(f);
		wait until rising_edge(clk);
		for i in 1 to 20 loop wait until rising_edge(clk); end loop;
		rstn<='1';
		wait;
	end process;

	-- the side wrote back: dump its images
	process
	file f	:text;
	variable l	:line;
	begin
		wait until fin(SIDE);
		for u in 0 to 1 loop
			file_open(f, "img" & integer'image(SIDE) & "_" & integer'image(u) & ".txt", write_mode);
			for i in 0 to ilen-1 loop
				write(l, img((SIDE*2+u)*ISZ+i)); writeline(f, l);
			end loop;
			file_close(f);
		end loop;
		std.env.finish;
		wait;
	end process;

	g: for s in SIDE to SIDE generate
		signal	RDn, WRn, CSn, A0, DACKn	:std_logic	:='1';
		signal	TC	:std_logic	:='0';
		signal	DRQ, INTn, DATOE	:std_logic;
		signal	c_RDn, c_WRn, d_RDn, d_WRn	:std_logic	:='1';
		signal	WDAT, c_WDAT, d_WDAT, RDAT	:std_logic_vector(7 downto 0)	:=(others=>'0');
		signal	dsel	:std_logic_vector(1 downto 0)	:="00";
		signal	indisk	:std_logic_vector(1 downto 0);
		signal	mounted	:std_logic_vector(1 downto 0)	:="00";
		signal	imgsize	:std_logic_vector(31 downto 0)	:=(others=>'0');
		signal	lba		:std_logic_vector(31 downto 0);
		signal	sd_rd, sd_wr	:std_logic_vector(1 downto 0);
		signal	sd_ack	:std_logic_vector(1 downto 0)	:="00";
		signal	baddr	:std_logic_vector(8 downto 0)	:=(others=>'0');
		signal	bdout, bdin	:std_logic_vector(7 downto 0);
		signal	bwr		:std_logic	:='0';
		signal	sd_busy	:boolean	:=false;
		signal	sd_last	:time		:=0 ns;
		signal	fdsync	:std_logic_vector(1 downto 0)	:="00";
		signal	saved	:boolean	:=false;		-- upstream: both units written back after the sync
		signal	dma_total, dma_n	:integer	:=0;
		signal	dma_wr, dma_en, dma_busy	:std_logic	:='0';
		type buf_t is array(0 to BSZ-1) of integer range 0 to 255;
		shared variable dbuf	:buf_t;		-- bytes the DMA writes, then the bytes it read
	begin
		RDn<=c_RDn and d_RDn;
		WRn<=c_WRn and d_WRn;
		WDAT<=d_WDAT when d_WRn='0' else c_WDAT;

		------------------------------------------------------------------ the two sides
		g0: if s=0 generate
			u: entity work.fdu generic map(40000) port map(
				RDn=>RDn, WRn=>WRn, CSn=>CSn, A0=>A0, WDAT=>WDAT, RDAT=>RDAT, DATOE=>DATOE,
				DACKn=>DACKn, DRQ=>DRQ, TC=>TC, INTn=>INTn,
				fd_motor=>'1', dsel=>dsel, eject=>"00", indisk=>indisk, mfm=>open,
				seekwait=>'0', txwait=>'0', hmssft=>hms, bitsft=>bsft, is_d88=>'1',
				mist_mounted=>mounted, mist_readonly=>conv_std_logic_vector(ROMASK, 2), mist_imgsize=>imgsize,
				mist_lba=>lba, mist_rd=>sd_rd, mist_wr=>sd_wr, mist_ack=>sd_ack,
				mist_buffaddr=>baddr, mist_buffdout=>bdout, mist_buffdin=>bdin,
				mist_buffwr=>bwr, sys_ce=>'1', clk=>clk, rstn=>rstn, dem_rstn=>rstn, opm_ct2=>'0'
			);
		end generate;

		g1: if s=1 generate
			signal	wren, wrbit, rdbit, step, sdir, wprt, trk0, index, side, readyn, mfm	:std_logic;
			signal	useln	:std_logic_vector(1 downto 0);
			signal	up_rd, up_wr, up_mnt, up_ack	:std_logic_vector(7 downto 0);
			signal	up_size	:std_logic_vector(63 downto 0);
			signal	fde_addr	:std_logic_vector(22 downto 0);
			signal	fde_rdat	:std_logic_vector(15 downto 0)	:=(others=>'0');
			signal	fde_wdat	:std_logic_vector(15 downto 0);
			signal	fde_wr	:std_logic;
			signal	fec_ah	:std_logic_vector(14 downto 0);
			signal	fec_al	:std_logic_vector(7 downto 0)	:=(others=>'0');
			signal	fec_we	:std_logic	:='0';
			signal	fec_fromde	:std_logic_vector(15 downto 0);
			signal	fec_tode	:std_logic_vector(15 downto 0)	:=(others=>'0');
			signal	fec_rd, fec_wr	:std_logic;
			signal	fec_busy	:std_logic	:='0';
		begin
			-- X68K_top: FDC_USELn from the IOC drive select, motor on; X68000.sv:817 (D88 mode)
			useln<="10" when dsel="00" else "01";
			up_mnt<="000000" & mounted;
			up_ack<="000000" & (sd_ack(1) or sd_ack(0)) & (sd_ack(1) or sd_ack(0));
			up_size<=x"00000000" & imgsize;
			sd_rd<=up_rd(1 downto 0);
			sd_wr<=up_wr(1 downto 0);

			fd: entity work.FDCs generic map(maxtrack=>85, maxbwidth=>160, sysclk=>40) port map(
				RDn=>RDn, WRn=>WRn, CSn=>CSn, A0=>A0, WDAT=>WDAT, RDAT=>RDAT, DATOE=>DATOE,
				DACKn=>DACKn, DRQ=>DRQ, TC=>TC, INTn=>INTn,
				WREN=>wren, WRBIT=>wrbit, RDBIT=>rdbit, STEP=>step, SDIR=>sdir, WPRT=>wprt,
				track0=>trk0, index=>index, side=>side, usel=>open, READY=>readyn,
				int0=>int0, int1=>int1, int2=>int0, int3=>int1,
				td0=>'1', td1=>'1', td2=>'1', td3=>'1',
				hmssft=>hms, busy=>open, mfm=>mfm, ismode=>'0',
				sclk=>clk, sys_ce=>sys_ce, fclk=>clk, fd_ce=>'1', rstn=>rstn
			);
			de: entity work.diskemu generic map(40000, 10000, 10) port map(
				sasi_din=>x"00", sasi_dout=>open, sasi_sel=>'0', sasi_bsy=>open,
				sasi_req=>open, sasi_ack=>'0', sasi_io=>open, sasi_cd=>open,
				sasi_msg=>open, sasi_scsi=>open,
				sxsi_bsy=>open, sxsi_req=>open, sxsi_io=>open, sxsi_cd=>open, sxsi_msg=>open, sxsi_dout=>open,
				sasi_rst=>'0', disk_mode=>'0',
				sxs0_idsel=>x"00", sxs0_cap=>(others=>'0'), sxs0_lba=>open, sxs0_rdreq=>open,
				sxs0_wrreq=>open, sxs0_syncreq=>open, sxs0_sectaddr=>open,
				sxs0_rddat=>x"00", sxs0_wrdat=>open, sxs0_bufbusy=>'0',
				fdc_useln=>useln, fdc_motorn=>"00", fdc_readyn=>readyn, fdc_wrenn=>wren,
				fdc_wrbitn=>wrbit, fdc_rdbitn=>rdbit, fdc_stepn=>step, fdc_sdirn=>sdir,
				fdc_track0n=>trk0, fdc_indexn=>index, fdc_siden=>side, fdc_wprotn=>wprt,
				fdc_eject=>"00", fdc_indisk=>indisk, fdc_trackwid=>'1', fdc_dencity=>'1',
				fdc_rpm=>'1', fdc_mfm=>mfm,
				fde_tracklen=>open, fde_ramaddr=>fde_addr, fde_ramrdat=>fde_rdat,
				fde_ramwdat=>fde_wdat, fde_ramwr=>fde_wr, fde_ramwait=>'0',
				fec_ramaddrh=>fec_ah, fec_ramaddrl=>fec_al, fec_ramwe=>fec_we,
				fec_ramrdat=>fec_fromde, fec_ramwdat=>fec_tode, fec_ramrd=>fec_rd, fec_ramwr=>fec_wr,
				fec_rambusy=>fec_busy, fec_fdsync=>fdsync,
				sram_cs=>'0', sram_addr=>(others=>'0'), sram_rdat=>open, sram_wdat=>(others=>'0'),
				sram_rd=>'0', sram_wr=>"00", sram_wp=>'0', sram_ld=>'0', sram_st=>'0',
				sram_ram_addr_a=>open, sram_ram_addr_b=>open,
				sram_ram_byteena_a=>open, sram_ram_data_a=>open,
				sram_ram_data_b=>open, sram_ram_wren_a=>open,
				sram_ram_wren_b=>open, sram_ram_q_a=>(others=>'0'), sram_ram_q_b=>(others=>'0'),
				mist_mounted=>up_mnt, mist_readonly=>conv_std_logic_vector(ROMASK, 8), mist_imgsize=>up_size,
				mist_lba=>lba, mist_rd=>up_rd, mist_wr=>up_wr, mist_ack=>up_ack,
				mist_buffaddr=>baddr, mist_buffdout=>bdout, mist_buffdin=>bdin,
				mist_buffwr=>bwr,
				initdone=>open, busy=>open,
				fclk=>clk, fd_ce=>'1', sclk=>clk, sys_ce=>sys_ce, rclk=>clk, ram_ce=>'1', rstn=>rstn
			);

			-- the sync request queues a save of each unit; an autosave (wrotecont, 3 s after a write)
			-- can queue another of the same unit in between: saved once each unit had a whole save that
			-- began after the request (the unit is diskemu's img_unit, set as the save starts)
			process
			alias pbegin is <<signal .tb_lockstep.g(1).g1.de.proc_begin :std_logic>>;
			alias pdone is <<signal .tb_lockstep.g(1).g1.de.fddone :std_logic>>;
			alias punit is <<signal .tb_lockstep.g(1).g1.de.img_unit :std_logic>>;
			variable got	:std_logic_vector(1 downto 0)	:="00";
			variable u	:integer;
			begin
				wait until fdsync="11";
				while got/="11" loop
					wait until pbegin='1';
					wait until pbegin='0';
					for i in 1 to 8 loop wait until rising_edge(clk); end loop;
					if(punit='1')then u:=1; else u:=0; end if;
					wait until pdone='1';
					got(u):='1';
				end loop;
				saved<=true;
				wait;
			end process;

			-- the host model must never move the drive or head select under the write gate (a real
			-- drive would write on the wrong track as well): the run stops here if it does
			process(clk)
			variable lu	:std_logic_vector(1 downto 0);
			variable ls	:std_logic;
			begin
				if rising_edge(clk) then
					assert not(wren='0' and useln/=lu)
						report "drive select changed under the write gate" severity failure;
					-- FDCs itself may flip the head output under its own write gate (MT writes): logged
					if(wren='0' and side/=ls)then
						report "NOTE head select changed under FDCs's write gate";
					end if;
					lu:=useln; ls:=side;
				end if;
			end process;

			-- fde port: memcont's track cache as an ideal RAM (registered address, as CACHEMEMN)
			process(clk)
			variable a	:integer;
			begin
				if rising_edge(clk) then
					a:=conv_integer(fde_addr);
					if(fde_wr='1')then fram(a):=conv_integer(fde_wdat); end if;
					fde_rdat<=conv_std_logic_vector(fram(a), 16);
				end if;
			end process;

			-- fec port: memcont's 256-word block moves (request seen on its rising edge, busy
			-- while the block moves; fec_we strobes the block into diskemu's buffer on a read)
			process
			variable b	:integer;
			variable isrd	:boolean;
			begin
				wait until rising_edge(clk) and (fec_rd='1' or fec_wr='1');
				isrd:=fec_rd='1';
				b:=conv_integer(fec_ah)*256;
				wait until rising_edge(clk);
				wait until rising_edge(clk);
				fec_busy<='1';
				wait until rising_edge(clk);
				for i in 0 to 255 loop
					fec_al<=conv_std_logic_vector(i, 8);
					if(isrd)then
						fec_tode<=conv_std_logic_vector(fram(b+i), 16);
						fec_we<='1';
						wait until rising_edge(clk);
					else
						wait until rising_edge(clk);
						wait for 1 ns;
						fram(b+i):=conv_integer(fec_fromde);
					end if;
				end loop;
				fec_we<='0';
				wait until rising_edge(clk);
				fec_busy<='0';
				wait until rising_edge(clk);
			end process;
		end generate;

		------------------------------------------------------------------ sd_* model
		-- ponytail: fixed 2 us request latency, one byte every 2 clocks (as tb_fdu)
		process
		variable u, b	:integer;
		variable isrd	:boolean;
		variable nreq	:integer	:=0;
		variable dl	:line;
		begin
			wait until rstn='1';
			wait for 1 us;
			wait until rising_edge(clk);
			imgsize<=conv_std_logic_vector(ilen, 32);
			wait until rising_edge(clk);
			mounted<="11";
			loop
				wait until rising_edge(clk) and (sd_rd(0)='1' or sd_rd(1)='1' or sd_wr(0)='1' or sd_wr(1)='1');
				sd_busy<=true;
				if(sd_rd(1)='1' or sd_wr(1)='1')then u:=1; else u:=0; end if;
				isrd:=sd_rd(u)='1';
				wait for 2 us;
				wait until rising_edge(clk);
				sd_ack(u)<='1';
				wait until rising_edge(clk);
				wait until rising_edge(clk);
				b:=conv_integer(lba(11 downto 0))*512;
				for i in 0 to 511 loop
					baddr<=conv_std_logic_vector(i, 9);
					if(isrd)then
						if(b+i<ilen)then bdout<=conv_std_logic_vector(img((s*2+u)*ISZ+b+i), 8);
						else bdout<=x"00"; end if;
						bwr<='1';
						wait until rising_edge(clk);
						bwr<='0';
						wait until rising_edge(clk);
					else
						wait until rising_edge(clk);
						wait until rising_edge(clk);
						if(b+i<ilen)then img((s*2+u)*ISZ+b+i):=conv_integer(bdin); end if;
					end if;
				end loop;
				sd_ack<="00";
				nreq:=nreq+1;
				if(nreq mod 512=0)then
					write(dl, "side " & integer'image(s) & " req " & integer'image(nreq) & " lba " & integer'image(conv_integer(lba(11 downto 0))) & " rd " & boolean'image(isrd) & " at " & time'image(now));
					writeline(output, dl);
				end if;
				sd_last<=now;
				sd_busy<=false;
				wait until rising_edge(clk);
			end loop;
		end process;

		------------------------------------------------------------------ DMA channel
		-- moves at most dma_total bytes, TC with the last; a cycle of 12 clocks, then a 400 ns gap
		process
		variable c	:integer;
		begin
			wait until rising_edge(clk);
			if(dma_en='0')then
				dma_n<=0;
			elsif(DRQ='1' and dma_n<dma_total)then
				dma_busy<='1';
				c:=dma_n;
				wait for 200 ns;
				wait until rising_edge(clk);
				DACKn<='0';
				if(dma_wr='1')then
					d_WDAT<=conv_std_logic_vector(dbuf(c), 8);
					d_WRn<='0';
				else
					d_RDn<='0';
				end if;
				if(c=dma_total-1)then TC<='1'; end if;
				for i in 1 to 12 loop wait until rising_edge(clk); end loop;
				if(dma_wr='0')then
					dbuf(c):=conv_integer(RDAT);
				end if;
				d_RDn<='1'; d_WRn<='1'; DACKn<='1'; TC<='0';
				dma_n<=c+1;
				for i in 1 to 16 loop wait until rising_edge(clk); end loop;
				dma_busy<='0';
			end if;
		end process;

		------------------------------------------------------------------ CPU: the command stream
		process
		file	lf	:text open write_mode is "ls" & integer'image(s) & ".log";
		type bytes_t is array(natural range <>) of integer;
		variable cb		:bytes_t(0 to 8);
		variable cbn	:integer;
		variable res	:bytes_t(0 to 15);
		variable resn	:integer;
		variable dead	:boolean	:=false;
		variable tdl, t0	:time;
		variable s1, s2	:positive;
		type pcn_t is array(0 to 1) of integer;
		variable pcn	:pcn_t	:=(0, 0);
		type rb_t is array(0 to 319) of integer;
		variable rbase	:rb_t	:=(others=>1);
		-- sectors upstream's MT write corrupts: FDCs flips the head select after the last data byte of
		-- a head's EOT sector while that sector's CRC and gap 3 are still going out (fit-log, upstream
		-- defects), so that sector loses its CRC and the other head's sector under it takes the tail.
		-- The host model rewrites them before it reads them, and before the end.
		type ps_t is array(0 to 319) of std_logic_vector(7 downto 0);
		variable psn	:ps_t	:=(others=>(others=>'0'));
		variable ll		:line;
		variable intok	:boolean;
		variable nmov	:integer;
		variable w, d, hd, c, h, r, n, eot, sz, cnt, mt, sk, t, k0, k1, x	:integer;

		procedure cyc(m :integer) is begin
			for i in 1 to m loop wait until rising_edge(clk); end loop;
		end procedure;
		procedure pick(m :integer; v :out integer) is
		variable f	:real;
		begin
			uniform(s1, s2, f);
			v:=integer(trunc(f*real(m)));
			if(v>=m)then v:=m-1; end if;
			if(v<0)then v:=0; end if;
		end procedure;
		procedure msr(v :out std_logic_vector(7 downto 0)) is begin
			wait until rising_edge(clk); CSn<='0'; A0<='0'; c_RDn<='0';
			cyc(12); v:=RDAT; CSn<='1'; c_RDn<='1'; cyc(8);
		end procedure;
		procedure wcmd(b :integer) is
		variable m	:std_logic_vector(7 downto 0);
		begin
			if(dead)then return; end if;
			loop
				msr(m);
				exit when m(7)='1' and m(6)='0';
				if(now>tdl)then dead:=true; return; end if;
			end loop;
			CSn<='0'; A0<='1'; c_WDAT<=conv_std_logic_vector(b, 8); c_WRn<='0'; cyc(12);
			c_WRn<='1'; CSn<='1'; cyc(12);
		end procedure;
		procedure rres is
		variable m	:std_logic_vector(7 downto 0);
		begin
			resn:=0;
			if(dead)then return; end if;
			loop
				loop
					msr(m);
					exit when m(7)='1';
					if(now>tdl)then dead:=true; return; end if;
				end loop;
				exit when m(6)='0' or m(4)='0' or resn=16;
				CSn<='0'; A0<='1'; c_RDn<='0'; cyc(12);
				res(resn):=conv_integer(RDAT); resn:=resn+1;
				c_RDn<='1'; CSn<='1'; cyc(12);
			end loop;
		end procedure;
		procedure wint is begin
			intok:=false;
			if(dead)then return; end if;
			if(INTn/='0' and tdl>now)then wait until INTn='0' for tdl-now; end if;
			intok:=INTn='0';
			if(not intok)then dead:=true; end if;
			wait for THOST;
		end procedure;
		procedure send is begin
			for i in 0 to cbn-1 loop wcmd(cb(i)); end loop;
		end procedure;
		-- the transcript line: index, name, command bytes, interrupt, result bytes, DMA bytes
		procedure logcmd(k :integer; name :string; data :boolean) is begin
			write(ll, integer'image(k) & " " & name & " C");
			for i in 0 to cbn-1 loop write(ll, " " & hx(cb(i))); end loop;
			if(intok)then write(ll, string'(" I1")); else write(ll, string'(" I0")); end if;
			write(ll, string'(" R"));
			for i in 0 to resn-1 loop write(ll, " " & hx(res(i))); end loop;
			write(ll, " D " & integer'image(nmov));
			if(data)then
				write(ll, string'(" "));
				for i in 0 to nmov-1 loop write(ll, hx(dbuf(i))); end loop;
			end if;
			if(not data and nmov>0)then
				-- the bytes a write moved, for the compare's track model (an @ token: never compared)
				write(ll, string'(" @W"));
				for i in 0 to nmov-1 loop write(ll, hx(dbuf(i))); end loop;
			end if;
			if(dead)then write(ll, string'(" TIMEOUT")); end if;
			write(ll, " @" & integer'image(t0 / 1 us) & " @P" & integer'image(pcn(d)));
			writeline(lf, ll);
		end procedure;
		-- a command with a data phase: DMA moves up to cnt bytes, then the result phase
		procedure xcmd(cnt :integer; wr :std_logic) is begin
			dma_total<=cnt; dma_wr<=wr;
			wait until rising_edge(clk);
			dma_en<='1';
			send;
			wint;
			if(dma_busy='1')then wait until dma_busy='0'; end if;
			nmov:=dma_n;
			dma_en<='0';
			rres;
		end procedure;
		procedure sel(dr :integer) is begin
			if(dr=0)then dsel<="00"; else dsel<="01"; end if;
			cyc(40);
		end procedure;
		procedure fillw(cnt :integer) is
		variable a, m, sm	:integer;
		begin
			pick(256, a); pick(128, m); pick(10, sm);
			for i in 0 to cnt-1 loop
				if(sm=0)then dbuf(i):=a; else dbuf(i):=(a+i*(2*m+1)) mod 256; end if;
			end loop;
		end procedure;
		procedure poison(tt, ix :integer) is begin
			if(ix>=0 and ix<=7)then psn(tt)(ix):='1'; end if;
		end procedure;
		-- the flip at head hh's EOT sector on track tt (head 0 track to = tt-hh)
		-- raw-track layout as diskemu builds it (and fdu's table): 2HD MFM, sync of sector k at
		-- 81 + sum(65 + size + gap3); C5 H0 holds four 256-byte sectors and four of 1024 (gap3 54),
		-- every other track eight of 1024 (gap3 116)
		impure function secsz(tt, k :integer) return integer is begin
			if((tt mod 160)=10 and rbase(tt)=1 and k<4)then return 256; end if;
			return 1024;
		end function;
		impure function gap3(tt :integer) return integer is begin
			if((tt mod 160)=10 and rbase(tt)=1)then return 54; end if;
			return 116;
		end function;
		impure function secpos(tt, k :integer) return integer is
		variable p	:integer;
		begin
			p:=81;
			for j in 0 to k-1 loop p:=p+65+secsz(tt, j)+gap3(tt); end loop;
			return p;
		end function;
		-- the sectors of track ot that FDCs's head flip at the end of track tt's sector ix can reach: the
		-- second CRC byte and gap 3 go out under the write gate on the other head, at the same angle
		impure function landing(tt, ix, ot :integer) return std_logic_vector is
		variable v	:std_logic_vector(7 downto 0);
		variable dend	:integer;
		begin
			v:=(others=>'0');
			dend:=secpos(tt, ix)+65+secsz(tt, ix);
			for k in 0 to 7 loop
				if(secpos(ot, k)<dend+gap3(tt) and secpos(ot, k)+65+secsz(ot, k)>dend-2)then v(k):='1'; end if;
			end loop;
			return v;
		end function;
		-- the flip at head hh's EOT sector on track tt (head 0 track to = tt-hh)
		procedure flip(tt, hh, eo :integer) is
		variable ix, ot	:integer;
		variable v	:std_logic_vector(7 downto 0);
		begin
			ix:=eo-rbase(tt);
			poison(tt, ix);
			ot:=tt-hh+(1-hh);
			if(ix>=0 and ix<=7)then
				v:=landing(tt, ix, ot);
				for k in 0 to 7 loop if(v(k)='1')then poison(ot, k); end if; end loop;
			end if;
		end procedure;
		-- rewrite one poisoned sector (track tt, head hh, cylinder cy) with a one-sector Write Data
		procedure scrub(k, dr, cy, hh, tt :integer) is
		variable ix, rr, nn	:integer;
		begin
			ix:=0;
			for i in 7 downto 0 loop if(psn(tt)(i)='1')then ix:=i; end if; end loop;
			rr:=rbase(tt)+ix;
			nn:=3;
			if(cy=5 and hh=0 and rbase(tt)=1 and ix<4)then nn:=1; end if;
			-- read it first: the compare checks fdu's copy against what the transcript last wrote there
			-- (upstream's copy is the damaged one and is not compared)
			intok:=true; resn:=0; nmov:=0;
			cbn:=9; cb(0):=16#46#; cb(1):=hh*4+dr; cb(2):=cy; cb(3):=hh; cb(4):=rr; cb(5):=nn; cb(6):=rr;
			cb(7):=16#1b#; cb(8):=16#ff#;
			xcmd(128*2**nn, '0'); logcmd(k, "SCRUBCHK", true);
			intok:=true; resn:=0; nmov:=0;
			fillw(128*2**nn);
			cbn:=9; cb(0):=16#45#; cb(1):=hh*4+dr; cb(2):=cy; cb(3):=hh; cb(4):=rr; cb(5):=nn; cb(6):=rr;
			cb(7):=16#1b#; cb(8):=16#ff#;
			xcmd(128*2**nn, '1'); logcmd(k, "SCRUB", false);
			psn(tt)(ix):='0';
		end procedure;

		begin
			-- landing() self-check: seed 63 (head 1 R5's end reaches C5 H0's R8 only) and a 1024-byte pair
			-- (the same index only)
			assert landing(11, 4, 10)="10000000" report "landing: C5 H1 R5 -> C5 H0" severity failure;
			assert landing(10, 4, 11)="00000100" report "landing: C5 H0 R5 -> C5 H1" severity failure;
			assert landing(4, 4, 5)="00010000" report "landing: 1024-byte R5 -> other head" severity failure;
			s1:=SEED; s2:=SEED*7+13;
			wait until rstn='1';
			wait until indisk="11" for 5000 ms;
			if(indisk/="11")then
				write(ll, string'("MOUNT TIMEOUT")); writeline(lf, ll); dead:=true;
			end if;
			write(ll, "side " & integer'image(s) & " mounted at " & time'image(now)); writeline(output, ll);
			cyc(4000);
			-- drain the ready-change interrupts of the mount (not compared)
			for i in 1 to 8 loop
				tdl:=now+TMO;
				cbn:=1; cb(0):=16#08#; send; rres;
				exit when resn>=1 and res(0)=16#80#;
			end loop;
			tdl:=now+TMO;
			cbn:=3; cb(0):=16#03#; cb(1):=16#ff#; cb(2):=16#02#; send;	-- SPECIFY: SRT=F, DMA mode
			-- power-up head positions are arbitrary (upstream FDemu starts at cylinder 127): recalibrate
			-- each drive twice, as the IPL does (not compared)
			for dr in 0 to 1 loop
				sel(dr);
				for i in 1 to 2 loop
					tdl:=now+TMO;
					cbn:=2; cb(0):=16#07#; cb(1):=dr; send; wint;
					cbn:=1; cb(0):=16#08#; send; rres;
				end loop;
			end loop;
			sel(0);
			for k in 1 to NCMD loop
				exit when dead;
				if(k mod 10=1)then
					write(ll, "side " & integer'image(s) & " command " & integer'image(k) & " at " & time'image(now));
					writeline(output, ll);
				end if;
				tdl:=now+TMO;
				t0:=now;
				intok:=true; resn:=0; nmov:=0;
				pick(100, w); pick(2, d); pick(2, hd);
				sel(d);
				if(w<4)then
					cbn:=2; cb(0):=16#07#; cb(1):=d; send; wint;
					cbn:=1; cb(0):=16#08#; send; rres;
					cbn:=2; cb(0):=16#07#;
					if(pcn(d)>77)then pcn(d):=pcn(d)-77; else pcn(d):=0; end if;
					logcmd(k, "RECAL", false);
				elsif(w<14)then
					pick(20, x);
					if(x=0)then pick(3, c); c:=c+77; else pick(77, c); end if;
					if(ERRPCT>0)then
						pick(100, x);
						if(x<ERRPCT)then c:=5; hd:=0; end if;
					end if;
					cbn:=3; cb(0):=16#0f#; cb(1):=hd*4+d; cb(2):=c; send; wint;
					cbn:=1; cb(0):=16#08#; send; rres;
					cbn:=3; cb(0):=16#0f#;
					pcn(d):=c;
					logcmd(k, "SEEK", false);
				elsif(w<17)then
					cbn:=1; cb(0):=16#08#; send; rres;
					logcmd(k, "SIS", false);
				elsif(w<20)then
					cbn:=2; cb(0):=16#04#; cb(1):=hd*4+d; send; rres;
					logcmd(k, "SDS", false);
				elsif(w<28)then
					-- Read ID returns the next ID under the head: right after a one-sector read it is the
					-- following sector on both sides, whatever their rotation phase
					if(pcn(d)<=76)then
						t:=d*160+pcn(d)*2+hd;
						while(psn(t)/="00000000")loop scrub(k, d, pcn(d), hd, t); end loop;
						pick(8, r); r:=r+rbase(t);
						n:=3;
						if(pcn(d)=5 and hd=0 and rbase(t)=1 and r<5)then n:=1; end if;
						cbn:=9; cb(0):=16#46#; cb(1):=hd*4+d; cb(2):=pcn(d); cb(3):=hd; cb(4):=r; cb(5):=n;
						cb(6):=r; cb(7):=16#1b#; cb(8):=16#ff#;
						xcmd(128*2**n, '0'); logcmd(k, "PREREAD", true);
						intok:=true; resn:=0; nmov:=0;
					end if;
					cbn:=2; cb(0):=16#4a#; cb(1):=hd*4+d; send; wint; rres;
					logcmd(k, "READID", false);
				elsif(w<82 and pcn(d)>76)then
					-- past the last cylinder each miss costs upstream 800 ms: seek back instead
					pick(77, c);
					cbn:=3; cb(0):=16#0f#; cb(1):=hd*4+d; cb(2):=c; send; wint;
					cbn:=1; cb(0):=16#08#; send; rres;
					cbn:=3; cb(0):=16#0f#;
					pcn(d):=c;
					logcmd(k, "SEEK", false);
				elsif(w<82)then
					-- the read/write family: C, H, R, N, EOT, GPL, DTL (STP for scans)
					c:=pcn(d);
					-- mostly what the track holds (a miss costs the bit-level side 3 turns)
					pick(33, x); if(x=0)then pick(80, c); end if;
					h:=hd;
					pick(50, x); if(x=0)then h:=1-hd; end if;
					t:=d*160+pcn(d)*2+hd;
					pick(33, x);
					if(x=0)then r:=rbase(t)+8; else pick(8, r); r:=r+rbase(t); end if;
					n:=3;
					if(pcn(d)=5 and hd=0 and rbase(t)=1 and r<5)then n:=1; end if;
					pick(20, x);
					if(x=0)then pick(3, n); n:=n+1; end if;
					sz:=128*2**n;
					pick(10, x);
					eot:=r;
					if(x>=5)then pick(rbase(t)+8-r, x); eot:=r+x; end if;
					if(eot<r)then eot:=r; end if;
					if(n=1 and pcn(d)=5 and hd=0 and eot>4)then eot:=4; end if;
					if(ERRPCT>0 and pcn(d)=5 and hd=0 and rbase(t)=1 and c=5 and h=0)then
						pick(100, x);
						if(x<ERRPCT*2)then pick(2, r); r:=r+5; n:=3; sz:=1024; eot:=r; end if;
					end if;
					mt:=0; sk:=0;
					cnt:=(eot-r+1)*sz;
					pick(100, x);
					if((w<56 or (w>=62 and w<77)) and x<MTPCT)then
						mt:=16#80#;
						if(hd=0)then cnt:=cnt+eot*sz; end if;
					end if;
					pick(5, x);
					if(w<62 and x=0)then sk:=16#20#; end if;
					if(cnt>BSZ)then cnt:=BSZ; end if;
					if(ERRPCT>0)then
						pick(100, x);
						if(x<ERRPCT and w<62 and cnt+sz<=BSZ)then cnt:=cnt+sz; end if;
					end if;
					if(w<62 or w>=77)then
						while(psn(t)/="00000000")loop scrub(k, d, pcn(d), hd, t); end loop;
						if(mt/=0 and hd=0)then
							while(psn(t+1)/="00000000")loop scrub(k, d, pcn(d), 1, t+1); end loop;
						end if;
						intok:=true; resn:=0; nmov:=0;
					end if;
					cbn:=9; cb(1):=hd*4+d; cb(2):=c; cb(3):=h; cb(4):=r; cb(5):=n; cb(6):=eot;
					cb(7):=16#1b#; cb(8):=16#ff#;
					if(w<48)then
						cb(0):=16#46#+mt+sk; xcmd(cnt, '0'); logcmd(k, "READ", true);
					elsif(w<56)then
						cb(0):=16#4c#+mt+sk; xcmd(cnt, '0'); logcmd(k, "READDEL", true);
					elsif(w<62)then
						-- read diagnostic: EOT sectors from the index
						cnt:=eot*sz; if(cnt>BSZ)then cnt:=BSZ; end if;
						cb(0):=16#42#; xcmd(cnt, '0'); logcmd(k, "READDIAG", true);
					elsif(w<72)then
						fillw(cnt); cb(0):=16#45#+mt; xcmd(cnt, '1'); logcmd(k, "WRITE", false);
					elsif(w<77)then
						fillw(cnt); cb(0):=16#49#+mt; xcmd(cnt, '1'); logcmd(k, "WRITEDEL", false);
					else
						-- scans, STP 1: all 0xFF (matches anything), 0x00 or 0xFE (low/high met without
						-- equality) or bytes that miss
						pick(4, x);
						fillw(cnt);
						if(x=0)then for i in 0 to cnt-1 loop dbuf(i):=255; end loop; end if;
						pick(3, sk);
						if(x=1)then
							for i in 0 to cnt-1 loop if(sk=1)then dbuf(i):=254; else dbuf(i):=0; end if; end loop;
						end if;
						cb(8):=1;
						if(sk=0)then cb(0):=16#51#; xcmd(cnt, '1'); logcmd(k, "SCANEQ", false);
						elsif(sk=1)then cb(0):=16#59#; xcmd(cnt, '1'); logcmd(k, "SCANLOW", false);
						else cb(0):=16#5d#; xcmd(cnt, '1'); logcmd(k, "SCANHIGH", false); end if;
					end if;
					if(w>=62 and w<77 and c=pcn(d) and h=hd)then
						-- what the write rewrote is clean; an MT write poisons at each head's EOT
						for i in r to eot loop
							if(i-rbase(t)>=0 and i-rbase(t)<=7)then psn(t)(i-rbase(t)):='0'; end if;
						end loop;
						if(mt/=0 and pcn(d)<=76)then
							if(hd=0)then
								flip(t, 0, eot);
								-- the write then goes on at head 1 R=1..EOT: what the first flip hit there is rewritten
								-- (as far as the DMA count reached, and only when the sectors are the write's size)
								if(rbase(t+1)=1 and sz=1024)then
									for i in 1 to eot loop
										if(i-1<=7 and i<=cnt/sz-(eot-r+1))then psn(t+1)(i-1):='0'; end if;
									end loop;
								end if;
								flip(t+1, 1, eot);
							else flip(t, 1, eot); end if;
						end if;
					end if;
				elsif(w>=96)then
					-- SPECIFY: step rate and head unload/load times change, DMA mode stays
					pick(256, x); pick(64, c);
					cbn:=3; cb(0):=16#03#; cb(1):=x; cb(2):=c*4; send;
					logcmd(k, "SPECIFY", false);
				else
					-- write ID: 8 x N=3 on a track the image holds with that size; new R half the time
					if(pcn(d)>76 or (pcn(d)=5 and hd=0))then
						cbn:=2; cb(0):=16#4a#; cb(1):=hd*4+d; send; wint; rres;
						logcmd(k, "READID", false);
					else
						t:=d*160+pcn(d)*2+hd;
						pick(2, x);
						if(x=0)then rbase(t):=1; else rbase(t):=17; end if;
						for i in 0 to 7 loop
							dbuf(i*4):=pcn(d); dbuf(i*4+1):=hd; dbuf(i*4+2):=rbase(t)+i; dbuf(i*4+3):=3;
						end loop;
						pick(256, x);
						cbn:=6; cb(0):=16#4d#; cb(1):=hd*4+d; cb(2):=3; cb(3):=8; cb(4):=16#74#; cb(5):=x;
						xcmd(32, '1'); logcmd(k, "WRITEID", false);
						psn(t):=(others=>'0');
					end if;
				end if;
			end loop;
			-- scrub what is still poisoned, so both images hold what the host wrote
			for dr in 0 to 1 loop
				for tt in dr*160 to dr*160+153 loop
					if(psn(tt)/="00000000" and not dead)then
						sel(dr);
						tdl:=now+TMO;
						if(pcn(dr)/=(tt-dr*160)/2)then
							pcn(dr):=(tt-dr*160)/2;
							intok:=true; resn:=0; nmov:=0;
							cbn:=3; cb(0):=16#0f#; cb(1):=dr; cb(2):=pcn(dr); send; wint;
							cbn:=1; cb(0):=16#08#; send; rres;
							cbn:=3; cb(0):=16#0f#;
							d:=dr; logcmd(NCMD+1, "SEEK", false);
						end if;
						d:=dr;
						while(psn(tt)/="00000000")loop
							tdl:=now+TMO;
							scrub(NCMD+1, dr, pcn(dr), (tt-dr*160) mod 2, tt);
						end loop;
					end if;
				end loop;
			end loop;
			write(ll, string'("END")); writeline(lf, ll);
			-- write the images back: upstream on its sync request, fdu after every command
			if(s=1)then
				fdsync<="11"; cyc(16); fdsync<="00";
				wait until saved;
			end if;
			loop
				wait for 1 ms;
				exit when not sd_busy and now-sd_last>50 ms;
			end loop;
			fin(s)<=true;
			wait;
		end process;
	end generate;
end sim;
