-- SPDX-License-Identifier: GPL-3.0-or-later
-- Disk inserted at the IPL's "no disk" wait: fdu + upstream's IOcont on one bus, the mount sequencing of
-- x68000_pocket.sv (mount_count, fdd_eject_d, img_mounted_d) and a script that issues the bus cycles of the
-- X68000 IPL ROM (IPLROM 1.0, disassembled from upstream's boot.rom; addresses in the comments):
--   init        FF0CC2 E9C003=60, FF0D04 E9C001=06, SPECIFY, _B_DRVCHK 3/5/7 on the 4 drives
--   boot        FF02FC per drive: _B_DRVSNS polls (not ready), _B_EJECT
--   wait loop   FF01F4 _B_DRVCHK 4, FF01F8 _B_DRVSNS on drives 0-3 until ST3 READY (bit 29 of d0)
--   insertion   FF0198 _B_DRVCHK 5, FF02D8, FF0314: _B_DRVSNS, _B_RECALI, _B_READID, _B_READ of C0 H0 R1
-- with the IOC interrupt handlers FF1134 (FDC, vector 60) and FF11FE (FDD, vector 61).
-- The poll counts of the boot phase are shortened (10001 + 128 per drive in the ROM); they change no state.
-- Prints CHECK FAIL lines, then PASS or FAIL.
LIBRARY IEEE;
USE IEEE.STD_LOGIC_1164.ALL;
USE IEEE.STD_LOGIC_ARITH.ALL;
USE IEEE.STD_LOGIC_UNSIGNED.ALL;
USE STD.TEXTIO.ALL;

entity tb_ipl_insert is
generic(
	EJECT_BEFORE	:integer	:=1;	-- 1: the IPL's boot phase ejects the 4 empty drives, as the ROM does
	WAITS			:integer	:=1;	-- seekwait/txwait (the menu's FDD wait)
	BADBOOT			:integer	:=0;	-- 1: the boot sector read comes back wrong (not 0x60): the IPL ejects, then a Reset
	RST_LONG		:integer	:=0;	-- the Reset's floppy remount: 0 short pulse (an internal reset, or the Reset
										-- action under Manual), 1 long pulse (x68_disk_swap's restore under Auto)
	MIXED			:integer	:=0;	-- 1: the Reset is x68_disk_swap's restore pair and drive 1's file is a DIM:
										-- drive 1 mounts RGAP_US after drive 0 and img_size (shared) becomes the
										-- DIM's size; after the Reset the IPL reads drive 0's boot sector again
	RGAP_US			:integer	:=505000;	-- x68_disk_swap's restore spacing (50-51 ticks of 10 ms; 823d529: 10-20 ms)
	FIRSTBOOT		:integer	:=0;	-- 1: the core load instead: x68_media's data table scan mounts drive 0 (XDF) and,
										-- a few clocks later, drive 1 (DIM) before the machine starts; the IPL boots
										-- drive 0 at once (no "no disk" wait)
	SCAN_LONG		:integer	:=0		-- the scan's floppy mounts: 0 short pulse (x68_media since the fix), 1 long
										-- (before it: fdu took both sizes 0.42 s later from the last mount)
);
end tb_ipl_insert;

architecture sim of tb_ipl_insert is
constant	TCLK	:time	:=25 ns;
signal	clk		:std_logic	:='0';
signal	rstn	:std_logic	:='0';
signal	srstn	:std_logic	:='1';	-- the 68000 reset (X68K_top srstn): FDC and IOC, not the media
signal	crstn	:std_logic;
signal	img_short	:std_logic	:='0';	-- x68_media: the mount takes the short pulse
signal	img_mounted1, img_short1	:std_logic	:='0';	-- drive 1's S_MOUNT (MIXED), its img_short
signal	mount_count1	:std_logic_vector(23 downto 0)	:=(others=>'0');
signal	fdd_eject_d1, img_mounted_d1	:std_logic	:='0';
signal	rst_mnt1	:std_logic	:='0';	-- start drive 1's restore request (MIXED)
signal	c_act, d_req	:std_logic	:='0';	-- bus arbitration between the script and the DMA model
signal	sys_ce	:std_logic	:='0';
signal	done	:boolean	:=false;
-- X68000 bus
signal	addr	:std_logic_vector(23 downto 0)	:=(others=>'0');
signal	wdat, c_wdat, d_wdat	:std_logic_vector(7 downto 0)	:=(others=>'0');
signal	rd, wr, c_rd, c_wr, d_rd, d_wr	:std_logic	:='0';
signal	iou_rdat, fdc_rdat	:std_logic_vector(7 downto 0);
signal	iou_oe, fdc_oe	:std_logic;
signal	int, iack	:std_logic	:='0';
signal	ivect, iackvect	:std_logic_vector(7 downto 0)	:=(others=>'0');
signal	fd_usel	:std_logic_vector(1 downto 0);
signal	fd_motor, fdc_cs, fdc_csn, rdn, wrn	:std_logic;
signal	feject	:std_logic_vector(3 downto 0);
signal	fdu_eject, indisk	:std_logic_vector(1 downto 0);
signal	diskin	:std_logic_vector(3 downto 0);
signal	DACKn	:std_logic	:='1';
signal	TC		:std_logic	:='0';
signal	DRQ, INTn, fdc_int	:std_logic;
signal	wt		:std_logic;
-- Pocket top (x68000_pocket.sv rst_block)
signal	img_mounted	:std_logic	:='0';
signal	mount_count	:std_logic_vector(23 downto 0)	:=(others=>'0');
signal	fdd_eject_d, img_mounted_d, disk_present	:std_logic	:='0';
signal	mounted, pfdeject	:std_logic_vector(1 downto 0);
signal	is_d88	:std_logic;
-- sd interface
signal	imgsize	:std_logic_vector(31 downto 0);	-- x68_media's img_size, shared by the drives
signal	imgsize0	:std_logic_vector(31 downto 0)	:=(others=>'0');	-- the IPL script's mounts
signal	dim_sel	:std_logic	:='0';	-- drive 1's DIM mount has put its size on img_size (MIXED)
signal	lba		:std_logic_vector(31 downto 0);
signal	sd_rd, sd_wr	:std_logic_vector(1 downto 0);
signal	sd_ack	:std_logic_vector(1 downto 0)	:="00";
signal	baddr	:std_logic_vector(8 downto 0)	:=(others=>'0');
signal	bdout, bdin	:std_logic_vector(7 downto 0);
signal	bwr		:std_logic	:='0';
signal	hmssft, bitsft	:std_logic	:='0';
signal	dma_en	:std_logic	:='0';
signal	dma_n	:integer	:=0;
signal	t_indisk	:time	:=0 ns;

type mem_t is array(0 to 2**16-1) of integer range 0 to 255;
shared variable mem	:mem_t;
type buf_t is array(0 to 1023) of integer range 0 to 255;
shared variable rbuf	:buf_t;

function hx(v :std_logic_vector(7 downto 0)) return string is
constant h	:string(1 to 16)	:="0123456789ABCDEF";
begin
	return h(conv_integer(v(7 downto 4))+1) & h(conv_integer(v(3 downto 0))+1);
end function;

begin
	clk<=not clk after TCLK/2 when not done;
	-- 10 MHz enable from the 40 MHz clock, as x68000_pocket.sv's div_sys
	process(clk)
	variable d	:integer	:=0;
	begin
		if rising_edge(clk) then
			d:=(d+1) mod 4;
			if(d=3)then sys_ce<='1'; else sys_ce<='0'; end if;
		end if;
	end process;
	process begin
		wait for 500 us; wait until rising_edge(clk); hmssft<='1'; wait until rising_edge(clk); hmssft<='0';
	end process;
	process begin
		wait for 16 us; wait until rising_edge(clk); bitsft<='1'; wait until rising_edge(clk); bitsft<='0';
	end process;

	rd<=c_rd or d_rd;
	wr<=c_wr or d_wr;
	wdat<=d_wdat when d_wr='1' else c_wdat;
	wt<='1' when WAITS=1 else '0';

	-- x68000_pocket.sv:420-471 for FDD0 (upstream X68000.sv:451-502)
	process(clk) begin
		if rising_edge(clk) then
			if(mount_count/=0)then mount_count<=mount_count-1; end if;
			if(img_mounted='1')then
				if(img_short='1')then mount_count<=x"00FFFF"; else mount_count<=x"FFFFFF"; end if;
				if(imgsize/=0)then disk_present<='1'; else disk_present<='0'; end if;
			end if;
		end if;
	end process;
	-- drive 1 (MIXED): the same sequencing, its own mount_count, the shared img_size
	process(clk) begin
		if rising_edge(clk) then
			if(mount_count1/=0)then mount_count1<=mount_count1-1; end if;
			if(img_mounted1='1')then
				if(img_short1='1')then mount_count1<=x"00FFFF"; else mount_count1<=x"FFFFFF"; end if;
			end if;
		end if;
	end process;
	imgsize<=x"00134100" when dim_sel='1' else imgsize0;
	fdd_eject_d1<='1' when mount_count1(23 downto 16)/=0 else '0';
	img_mounted_d1<='1' when fdd_eject_d1='0' and mount_count1/=0 else '0';
	-- x68_disk_swap's drive 1 request RGAP_US after drive 0's (FIRSTBOOT: x68_media's next S_MOUNT, a few clocks
	-- after drive 0's): S_MOUNT puts the DIM's size on img_size
	process begin
		wait until rst_mnt1='1';
		if(FIRSTBOOT=0)then wait for RGAP_US * 1 us; end if;
		wait until rising_edge(clk);
		dim_sel<='1';		-- img_size = 1,261,824: DIM (XDF + 256-byte header)
		if((FIRSTBOOT=0 and RST_LONG=0) or (FIRSTBOOT=1 and SCAN_LONG=0))then img_short1<='1'; end if;
		wait until rising_edge(clk); wait until rising_edge(clk);
		img_mounted1<='1';
		for i in 1 to 4 loop wait until rising_edge(clk); end loop;
		img_mounted1<='0'; img_short1<='0';
		wait;
	end process;
	fdd_eject_d<='1' when mount_count(23 downto 16)/=0 else '0';
	img_mounted_d<='1' when fdd_eject_d='0' and mount_count/=0 else '0';
	mounted<=img_mounted_d1 & img_mounted_d;
	crstn<=rstn and srstn;
	pfdeject<=fdd_eject_d1 & fdd_eject_d;
	is_d88<=not disk_present;		-- disk_mode = raw image and a disk present (x68_media is_raw for an XDF size)

	-- X68K_top.vhd: fdu and IOcont as wired there
	fdc_csn<=not fdc_cs;
	rdn<=not rd;
	wrn<=not wr;
	fdc_int<=not INTn;
	fdu_eject<=feject(1 downto 0) or pfdeject;
	diskin<="00" & indisk;
	fd: entity work.fdu generic map(40000) port map(
		RDn=>rdn, WRn=>wrn, CSn=>fdc_csn, A0=>addr(1), WDAT=>wdat, RDAT=>fdc_rdat, DATOE=>fdc_oe,
		DACKn=>DACKn, DRQ=>DRQ, TC=>TC, INTn=>INTn,
		fd_motor=>fd_motor, dsel=>fd_usel, eject=>fdu_eject, indisk=>indisk, mfm=>open,
		seekwait=>wt, txwait=>wt, hmssft=>hmssft, bitsft=>bitsft, is_d88=>is_d88, opm_ct2=>'0',
		mist_mounted=>mounted, mist_readonly=>"00", mist_imgsize=>imgsize,
		mist_lba=>lba, mist_rd=>sd_rd, mist_wr=>sd_wr, mist_ack=>sd_ack,
		mist_buffaddr=>baddr, mist_buffdout=>bdout, mist_buffdin=>bdin, mist_buffwr=>bwr,
		sys_ce=>sys_ce, clk=>clk, rstn=>crstn, dem_rstn=>rstn
	);
	iou: entity work.IOcont port map(
		addr=>addr, rdat=>iou_rdat, wdat=>wdat, rd=>rd, wr=>wr, datoe=>iou_oe,
		int=>int, ivect=>ivect, iack=>iack, iackvect=>iackvect,
		fd_dcontsel=>open, fd_drvled=>open, fd_drveject=>open, fd_drvejen=>open,
		fd_diskin=>diskin, fd_diskerr=>"0000",
		fd_drvsel=>open, fd_usel=>fd_usel, fd_drvhd=>open, fd_drvmt=>fd_motor,
		fd_feject=>feject, fd_LED=>open, fd_lock=>open,
		fdc_cs=>fdc_cs, fdc_int=>fdc_int, hdd_int=>'0', prn_int=>'0',
		clk=>clk, ce=>sys_ce, rstn=>crstn
	);

	process begin
		wait until indisk(0)='1';
		t_indisk<=now;
	end process;

	-- sd_* model (tb_fdu's), unit 0; unit 1 (MIXED: the DIM's header read) gets the same bytes
	process
	file f	:text;
	variable l	:line;
	variable n, v, a, u	:integer;
	begin
		file_open(f, "test.xdf.txt", read_mode);
		readline(f, l); read(l, n);
		for i in 0 to n-1 loop
			readline(f, l); read(l, v); mem(i):=v;
		end loop;
		file_close(f);
		loop
			wait until rising_edge(clk) and sd_rd/="00";
			if(sd_rd(0)='1')then u:=0; else u:=1; end if;
			wait for 2 us;
			wait until rising_edge(clk);
			sd_ack(u)<='1';
			wait until rising_edge(clk);
			wait until rising_edge(clk);
			a:=conv_integer(lba(6 downto 0))*512;
			for i in 0 to 511 loop
				baddr<=conv_std_logic_vector(i,9);
				bdout<=conv_std_logic_vector(mem(a+i),8);
				bwr<='1';
				wait until rising_edge(clk);
				bwr<='0';
				wait until rising_edge(clk);
			end loop;
			sd_ack<="00";
			wait until rising_edge(clk);
		end loop;
	end process;

	-- DMA channel 0 reading (tb_fdu's), TC on byte 1023
	process
	variable c	:integer;
	begin
		wait until rising_edge(clk);
		if(dma_en='0')then
			dma_n<=0;
		elsif(DRQ='1')then
			c:=dma_n;
			d_req<='1';
			wait for 200 ns;
			loop wait until rising_edge(clk); exit when c_act='0'; end loop;
			DACKn<='0'; d_rd<='1';
			if(c=1023)then TC<='1'; end if;
			for i in 1 to 6 loop wait until rising_edge(clk); end loop;
			if(c<1024)then rbuf(c):=conv_integer(fdc_rdat); end if;
			d_rd<='0'; DACKn<='1'; TC<='0'; d_req<='0';
			dma_n<=c+1;
			wait until rising_edge(clk);
		end if;
	end process;

	------------------------------------------------------------------ the IPL
	process
	variable failed	:boolean	:=false;
	variable nchk	:integer	:=0;
	type b8_t is array(0 to 7) of std_logic_vector(7 downto 0);
	type res_t is array(0 to 3) of b8_t;
	variable c90	:res_t	:=(others=>(others=>x"00"));	-- $C90: 8 result bytes per drive
	variable c8f	:std_logic_vector(7 downto 0)	:=x"00";
	type f_t is array(0 to 3) of std_logic_vector(7 downto 0);
	variable flg	:f_t	:=(others=>x"00");		-- $9E2: drive control flags
	variable dst	:f_t	:=(others=>x"00");		-- $9E6: E94005 as last read per drive
	variable chg	:std_logic_vector(3 downto 0)	:="0000";	-- $9E7: changed
	variable m7, m6	:boolean	:=false;		-- $9E1 bits 7 and 6
	variable n61, n60	:integer	:=0;
	variable v, st3	:std_logic_vector(7 downto 0);
	variable t0	:time;
	variable polls	:integer;

	procedure cyc(n :integer) is begin
		for i in 1 to n loop wait until rising_edge(clk); end loop;
	end procedure;
	procedure say(s :string) is
	variable l	:line;
	begin
		write(l, now / 1 us); write(l, string'(" us  ")); write(l, s); writeline(output, l);
	end procedure;
	procedure chk(c :boolean; s :string) is begin
		nchk:=nchk+1;
		if(not c)then failed:=true; say("CHECK FAIL " & s); end if;
	end procedure;
	procedure bwr(a :std_logic_vector(23 downto 0); d :std_logic_vector(7 downto 0)) is begin
		wait until rising_edge(clk) and sys_ce='1' and d_req='0';
		c_act<='1'; addr<=a; c_wdat<=d; c_wr<='1'; cyc(8); c_wr<='0'; cyc(7); c_act<='0'; cyc(1);
	end procedure;
	procedure brd(a :std_logic_vector(23 downto 0); d :out std_logic_vector(7 downto 0)) is begin
		wait until rising_edge(clk) and sys_ce='1' and d_req='0';
		c_act<='1'; addr<=a; c_rd<='1'; cyc(8);
		if(iou_oe='1')then d:=iou_rdat; else d:=fdc_rdat; end if;
		c_rd<='0'; cyc(7); c_act<='0'; cyc(1);
	end procedure;
	-- FF11DC: the next result byte, if the FDC has one
	procedure nextres(d :out std_logic_vector(7 downto 0); more :out boolean) is
	variable m	:std_logic_vector(7 downto 0);
	begin
		more:=false;
		for i in 0 to 255 loop
			brd(x"e94001", m);
			if(m(7)='1')then
				if(m(6)='1' and m(4)='1')then brd(x"e94003", d); more:=true; end if;
				return;
			end if;
		end loop;
	end procedure;
	-- FF1134: FDC interrupt
	procedure fdc_handler is
	variable m, d	:std_logic_vector(7 downto 0);
	variable u, k	:integer;
	variable more, ok	:boolean;
	begin
		loop
			loop brd(x"e94001", m); exit when m(7)='1'; end loop;
			if(m(6)='0' and m(4)='0')then
				ok:=false;
				for i in 0 to 255 loop
					brd(x"e94001", m);
					if((m and x"d0")=x"80")then ok:=true; exit; end if;
				end loop;
				if(ok)then bwr(x"e94003", x"08"); end if;
			end if;
			ok:=false;
			for i in 0 to 255 loop
				brd(x"e94001", m);
				if((m and x"d0")=x"d0")then ok:=true; exit; end if;
			end loop;
			exit when not ok;
			brd(x"e94003", d);
			exit when d=x"80";
			u:=conv_integer(d(1 downto 0));
			if(d(7)='1' and c8f(u)='1')then
				loop nextres(d, more); exit when not more; end loop;
			else
				k:=0;
				loop
					if(k<8)then c90(u)(k):=d; end if;
					k:=k+1;
					nextres(d, more);
					exit when not more;
				end loop;
				if(c90(u)(0)(7)='1')then c8f(7):='1'; else c8f(u):='1'; end if;
			end if;
		end loop;
	end procedure;
	-- FF11FE: FDD (insert / eject) interrupt
	procedure fdd_handler is
	variable d	:std_logic_vector(7 downto 0);
	begin
		for n in 0 to 3 loop
			bwr(x"e94005", (flg(n) and x"c0") or conv_std_logic_vector(2**n, 8));
			brd(x"e94005", d);
			bwr(x"e94005", flg(n) and x"c0");
			if(d/=dst(n))then dst(n):=d; chg(n):='1'; end if;
		end loop;
	end procedure;
	-- the 68000 takes a pending IOC interrupt (level 1) between two bus cycles of the main line
	procedure irq is
	variable vv	:std_logic_vector(7 downto 0);
	begin
		while(int='1')loop
			vv:=ivect;
			wait until rising_edge(clk) and sys_ce='1';
			iackvect<=vv; iack<='1'; cyc(8); iack<='0'; cyc(8);
			if(vv=x"61")then n61:=n61+1; say("IOC interrupt, vector 61 (FDD)"); fdd_handler;
			elsif(vv=x"60")then n60:=n60+1; fdc_handler;
			else chk(false, "IOC vector " & hx(vv)); exit; end if;
		end loop;
	end procedure;
	-- FF9036: command bytes
	procedure wcmd(b :std_logic_vector(7 downto 0)) is
	variable m	:std_logic_vector(7 downto 0);
	begin
		loop brd(x"e94001", m); exit when (m and x"c0")=x"80"; end loop;
		bwr(x"e94003", b);
	end procedure;
	-- FF89CC: Sense Device Status
	procedure sds(u :integer; s :out std_logic_vector(7 downto 0)) is
	variable m	:std_logic_vector(7 downto 0);
	begin
		wcmd(x"04"); wcmd(conv_std_logic_vector(u, 8));
		loop brd(x"e94001", m); exit when (m and x"d0")=x"d0"; end loop;
		brd(x"e94003", s);
	end procedure;
	-- FF9070: motor on and drive select; FF90D6: motor-off countdown restarted
	procedure motor_on(u :integer) is
	variable s	:std_logic_vector(7 downto 0);
	begin
		if(not m7)then
			m7:=true;
			bwr(x"e94007", x"80" or conv_std_logic_vector(u, 8));
			if(not m6)then
				for i in 1 to 20 loop		-- ROM: up to 1 s of polls for the spin-up
					sds(u, s); exit when s(5)='1'; irq;
				end loop;
			end if;
			m6:=false;
		end if;
	end procedure;
	procedure cmd_end is begin
		if(m7 or m6)then m7:=false; m6:=true; end if;
		irq;
	end procedure;
	procedure drvsns(u :integer; s :out std_logic_vector(7 downto 0)) is begin
		motor_on(u); sds(u, s); cmd_end;
	end procedure;
	-- FF8DD2 modes 2-7: flags, then E94005 with the drive bit and without
	procedure drvchk(u, mode :integer) is begin
		case mode is
		when 2 => flg(u)(4):='1';
		when 3 => flg(u)(4):='0';
		when 4 => flg(u)(7):='1';
		when 5 => flg(u)(7):='0';
		when 6 => flg(u)(5):='1';
		when others => flg(u)(5):='0';
		end case;
		if(mode/=4 and mode/=5)then
			if(flg(u)(5)='1' or flg(u)(4)='1')then flg(u)(6):='1'; else flg(u)(6):='0'; end if;
		end if;
		bwr(x"e94005", (flg(u) and x"c0") or conv_std_logic_vector(2**u, 8));
		bwr(x"e94005", flg(u) and x"c0");
		irq;
	end procedure;
	-- FF8EE0: eject
	procedure eject(u :integer) is begin
		if(flg(u)(6)='0')then
			bwr(x"e94005", flg(u) or x"20" or conv_std_logic_vector(2**u, 8));
			bwr(x"e94005", (flg(u) or x"20") and x"e0");
		end if;
		irq;
	end procedure;
	-- FF9006: until the FDC is not busy (the handlers run meanwhile)
	procedure wait_idle(name :string) is
	variable m	:std_logic_vector(7 downto 0);
	variable t	:time	:=now;
	begin
		loop
			irq;
			brd(x"e94001", m);
			exit when (m and x"1f")=x"00";
			if(now-t>2000 ms)then chk(false, name & ": FDC busy for 2 s, MSR=" & hx(m)); exit; end if;
		end loop;
		irq;
	end procedure;

	-- FF0198 on: _B_RECALI, _B_READID, _B_READ of C0 H0 R1 on drive 0, compared with the image
	procedure boot_read is begin
			-- _B_RECALI
			motor_on(0);
			wcmd(x"07"); wcmd(x"00");
			wait_idle("RECALIBRATE");
			cmd_end;
			say("RECALIBRATE result ST0=" & hx(c90(0)(0)) & " PCN=" & hx(c90(0)(1)));
			chk(c90(0)(0)(6)='0', "RECALIBRATE abnormal (the IPL would eject): ST0=" & hx(c90(0)(0)));
			chk(c90(0)(0)=x"20" and c90(0)(1)=x"00", "RECALIBRATE result");
			-- _B_READID
			motor_on(0);
			wcmd(x"4a"); wcmd(x"00");
			wait_idle("READ ID");
			cmd_end;
			say("READ ID result " & hx(c90(0)(0)) & " " & hx(c90(0)(1)) & " " & hx(c90(0)(2)) & " " & hx(c90(0)(3)) &
				" " & hx(c90(0)(4)) & " " & hx(c90(0)(5)) & " " & hx(c90(0)(6)));
			chk(c90(0)(0)(6)='0', "READ ID abnormal (the IPL would eject): ST0=" & hx(c90(0)(0)));
			chk(c90(0)(6)=x"03", "READ ID N");
			-- _B_READ C0 H0 R1 N3, 1024 bytes (FF8ABE): SEEK to C0 (FF87B4), then READ DATA with EOT = R, TC ends it
			motor_on(0);
			wcmd(x"0f"); wcmd(x"00"); wcmd(x"00");
			wait_idle("SEEK");
			chk(c90(0)(0)=x"20" and c90(0)(1)=x"00", "SEEK result ST0=" & hx(c90(0)(0)));
			dma_en<='1';
			wcmd(x"46"); wcmd(x"00"); wcmd(x"00"); wcmd(x"00"); wcmd(x"01"); wcmd(x"03"); wcmd(x"01"); wcmd(x"1b");
			wcmd(x"ff");
			wait_idle("READ DATA");
			cmd_end;
			say("READ DATA result ST0=" & hx(c90(0)(0)) & " ST1=" & hx(c90(0)(1)) & " ST2=" & hx(c90(0)(2)) &
				", DMA bytes " & integer'image(dma_n));
			chk(c90(0)(0)(6)='0', "READ DATA abnormal (the IPL would eject): ST0=" & hx(c90(0)(0)));
			chk(dma_n=1024, "READ DATA moved " & integer'image(dma_n) & " bytes");
			for i in 0 to 1023 loop
				if(rbuf(i)/=mem(i))then chk(false, "boot sector byte " & integer'image(i)); exit; end if;
			end loop;
			dma_en<='0';
	end procedure;

	begin
		rstn<='0'; cyc(40); rstn<='1'; cyc(40);
		if(FIRSTBOOT=1)then
			-- x68_media's scan at the core load: S_MOUNT of VD0 (XDF), then of VD1 (DIM) as soon as it is done
			say("core load: the scan mounts drive 0 (XDF), then drive 1 (DIM)");
			imgsize0<=x"00134000";
			if(SCAN_LONG=0)then img_short<='1'; end if;
			cyc(2); img_mounted<='1'; cyc(4); img_mounted<='0'; img_short<='0';
			rst_mnt1<='1';
		end if;
		-- init
		bwr(x"e9c003", x"60");
		bwr(x"e9c001", x"06");
		wcmd(x"03"); wcmd(x"d0"); wcmd(x"10");		-- FF9122
		for u in 0 to 3 loop drvchk(u, 3); drvchk(u, 5); drvchk(u, 7); end loop;
		if(FIRSTBOOT=1)then
			-- the IPL finds drive 0 ready and boots it: each drive must have taken its own size (drive 0 XDF)
			t0:=now;
			loop
				drvsns(0, st3);
				exit when st3(5)='1' or now-t0>2000 ms;
			end loop;
			chk(st3(5)='1', "drive 0 never READY after the core load");
			say("core load: drive 0 READY after " & integer'image((now-t0) / 1 ms) & " ms");
			if(now-t0<1000 ms)then wait for 1000 ms-(now-t0); end if;
			chk(indisk(1)='1', "drive 1 (DIM) not in after the core load");
			drvchk(0, 5);
			boot_read;
		else
			-- boot with no disk
			for u in 0 to 3 loop
				for i in 1 to 24 loop drvsns(u, st3); chk(st3(5)='0', "READY with no disk"); end loop;
				if(EJECT_BEFORE=1)then eject(u); end if;
			end loop;
			chk(indisk="00", "indisk at start");
			-- the wait loop, 50 ms before the menu load
			drvchk(0, 4);
			say("wait loop, no disk");
			t0:=now;
			polls:=0;
			st3:=x"00";
			loop
				if(img_mounted='0' and mount_count=0 and disk_present='0' and now-t0>=50 ms)then
					-- x68_media S_MOUNT: img_size, then img_mounted for 4 clocks
					say("menu load: img_mounted pulse");
					imgsize0<=x"00134000";
					cyc(2); img_mounted<='1'; cyc(4); img_mounted<='0';
				end if;
				for u in 0 to 3 loop
					drvsns(u, st3);
					polls:=polls+1;
					exit when st3(5)='1';
				end loop;
				exit when st3(5)='1';
				if(now-t0>1500 ms)then exit; end if;
			end loop;
			chk(indisk(0)='1', "indisk(0) never rose after the mount");
			chk(st3(5)='1', "ST3 READY never seen by the wait loop, last ST3=" & hx(st3));
			say("indisk rose at " & integer'image(t_indisk / 1 us) & " us; READY seen after " &
				integer'image(polls) & " polls, ST3=" & hx(st3) & ", FDD interrupts " & integer'image(n61));
			chk(n61>=1, "no FDD interrupt (vector 61) for the insertion");
			bwr(x"e94005", x"01"); brd(x"e94005", v); bwr(x"e94005", x"00");
			chk(v(7)='1', "E94005 bit 7 clear with drive 0 selected: " & hx(v));
			chk(chg(0)='1' and dst(0)(7)='1', "FDD handler did not record drive 0 as inserted");
			-- FF0198: the boot attempt
			drvchk(0, 5);
			drvsns(0, st3);
			chk(st3(5)='1', "READY lost before the boot attempt");
			drvsns(0, st3);
			boot_read;
			chk(indisk(0)='1', "disk gone after the boot read");
			if(BADBOOT=1)then
				-- FF0378: the sector does not start with 0x60: FF0388 _B_EJECT (FF8F0A: _B_DRVCHK 7, 3, 1), back to the wait
				say("boot sector rejected: the IPL ejects drive 0");
				drvchk(0, 7); drvchk(0, 3); eject(0);
				chk(indisk(0)='0', "IPL eject left the disk in");
				drvchk(0, 4);
				t0:=now;
				loop
					for u in 0 to 3 loop drvsns(u, st3); chk(st3(5)='0', "READY after the IPL's eject"); end loop;
					exit when now-t0>600 ms;
				end loop;
				say("600 ms later: indisk=" & std_logic'image(indisk(0)) & ", disk_present=" & std_logic'image(disk_present) &
					", no READY: the IPL waits for ever");
				chk(indisk(0)='0' and disk_present='1', "state after the IPL's eject");
				-- Reset: srstn, then the floppy remount through x68_media on the drive's file (x68000_pocket.sv rst_block's
				-- fd_rmnt, short pulse, or x68_disk_swap's restore, long pulse under Auto): S_MOUNT's img_mounted
				srstn<='0'; cyc(40); srstn<='1'; cyc(2);
				if(RST_LONG=0)then img_short<='1'; end if;
				img_mounted<='1'; cyc(4); img_mounted<='0'; img_short<='0';
				if(MIXED=1)then rst_mnt1<='1'; end if;
				m7:=false; m6:=false;
				bwr(x"e9c003", x"60"); bwr(x"e9c001", x"06");
				wcmd(x"03"); wcmd(x"d0"); wcmd(x"10");
				t0:=now;
				loop
					drvsns(0, st3);
					exit when st3(5)='1' or now-t0>1000 ms;
				end loop;
				chk(st3(5)='1', "no READY after the Reset");
				say("Reset: READY again after " & integer'image((now-t0) / 1 ms) & " ms");
				if(MIXED=1)then
					-- drive 0 must keep its own (XDF) size: the boot sector read again, byte for byte
					-- past drive 1's mount (its size taken 0.42 s after it), its header read and its 0.4 s insertion
					if(now-t0<RGAP_US*1 us+900 ms)then wait for RGAP_US*1 us+900 ms-(now-t0); end if;
					chk(indisk(1)='1', "drive 1 (DIM) not in after the restore");
					say("restore pair, drive 1 a DIM " & integer'image(RGAP_US / 1000) & " ms after drive 0: boot read");
					drvchk(0, 5);
					boot_read;
				end if;
			end if;
		end if;
		say("checks " & integer'image(nchk) & ", FDC interrupts " & integer'image(n60));
		if(failed)then say("FAIL"); else say("PASS"); end if;
		done<=true;
		wait;
	end process;
end sim;
