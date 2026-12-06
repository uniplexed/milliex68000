-- SPDX-License-Identifier: GPL-3.0-or-later
LIBRARY	IEEE;
USE	IEEE.STD_LOGIC_1164.ALL;
USE IEEE.STD_LOGIC_ARITH.ALL;
USE	IEEE.STD_LOGIC_UNSIGNED.ALL;

-- Unified floppy subsystem prototype: replaces FDCs (bit-level uPD72065), FDemu and the D88
-- raw-track builder/write-back of diskemu, and diskemu_misterFDC/fdc_mister (XDF family).
-- The image is read per 512-byte sector through MiSTer's sd_* interface; a D88 track is not
-- rebuilt as raw MFM, only its sector headers are read into a small table on demand.
entity fdu is
generic(
	sysclk	:integer	:=40000		-- kHz
);
port(
	-- X68000 side (uPD72065 ports)
	RDn		:in std_logic;
	WRn		:in std_logic;
	CSn		:in std_logic;
	A0		:in std_logic;
	WDAT	:in std_logic_vector(7 downto 0);
	RDAT	:out std_logic_vector(7 downto 0);
	DATOE	:out std_logic;
	DACKn	:in std_logic;
	DRQ		:out std_logic;
	TC		:in std_logic;
	INTn	:out std_logic;

	fd_motor	:in std_logic;
	dsel	:in std_logic_vector(1 downto 0);
	eject	:in std_logic_vector(1 downto 0);
	indisk	:out std_logic_vector(1 downto 0);
	mfm		:out std_logic;
	seekwait	:in std_logic;
	txwait	:in std_logic;
	hmssft	:in std_logic;
	bitsft	:in std_logic;
	is_d88	:in std_logic;		-- image type of the mount (upstream: not disk_mode)
	opm_ct2	:in std_logic;	-- OPM CT2 (jt51 ct1): forces the drives ready, as upstream's FDC_READYm
	d88_real	:in std_logic	:='0';	-- D88: '1' turns at the real drive's speed, '0' at twice that (faster loads)

	-- image side: MiSTer sd_* block interface, slots FDD0/FDD1
	mist_mounted	:in std_logic_vector(1 downto 0);
	mist_readonly	:in std_logic_vector(1 downto 0);
	mist_imgsize	:in std_logic_vector(31 downto 0);
	mist_lba	:out std_logic_vector(31 downto 0);
	mist_rd		:out std_logic_vector(1 downto 0);
	mist_wr		:out std_logic_vector(1 downto 0);
	mist_ack	:in std_logic_vector(1 downto 0);
	mist_buffaddr	:in std_logic_vector(8 downto 0);
	mist_buffdout	:in std_logic_vector(7 downto 0);
	mist_buffdin	:out std_logic_vector(7 downto 0);
	mist_buffwr	:in std_logic;

	dirty	:out std_logic;		-- the sector window holds a write not yet written back (either drive)
	busy	:out std_logic;		-- the image port has a request, a latched request or an SD transfer in flight

	sys_ce	:in std_logic	:='1';
	clk		:in std_logic;
	rstn	:in std_logic;			-- controller (upstream: FDCs / fdc_mister on srstn, the 68000 RESET)
	dem_rstn	:in std_logic	-- media: mounts, image window, sector table, rotation (upstream dem_rstn)
);
end fdu;

architecture rtl of fdu is
-- image byte port
signal	img_addr, f_addr, b_addr	:std_logic_vector(23 downto 0);
signal	img_rd, img_wr, img_sync, f_rd, f_wr, f_sync, b_rd	:std_logic;
signal	img_unit	:std_logic;
signal	img_wdat, img_rdat, f_wdat	:std_logic_vector(7 downto 0);
signal	img_busy	:std_logic;
signal	cur_lba		:std_logic_vector(14 downto 0);
signal	cur_unit	:std_logic;
signal	cur_v		:std_logic;
signal	wrote		:std_logic;
type ss_t is (ss_idle, ss_wb, ss_wb2, ss_rd, ss_rd2);
signal	ss		:ss_t;
signal	pend_wr	:std_logic;
signal	rq_rd, rq_wr, rq_sync, do_rd, do_wr, do_sync	:std_logic;	-- requests that arrived while the window was busy
signal	q_addr	:std_logic_vector(23 downto 0);	-- the request being served
signal	q_wdat	:std_logic_vector(7 downto 0);
signal	q_unit	:std_logic;
signal	w_addr	:std_logic_vector(8 downto 0);
signal	w_wdat	:std_logic_vector(7 downto 0);
signal	bufq	:std_logic_vector(7 downto 0);
signal	buf_we, mist_we	:std_logic;
signal	tbl_rdyx, f_busy	:std_logic;
signal	ack		:std_logic;
signal	quiet	:integer range 0 to sysclk*100;	-- clocks with the image port idle; 0.1 s flushes a dirty window

-- per drive media description
signal	d88, wprot, isdim, is2hs, hd80	:std_logic_vector(1 downto 0);
signal	mode0, mode1	:std_logic_vector(1 downto 0);	-- D88 media: 00 2D, 01 2DD, 10 2HD, 11 1.44M
signal	spt0, spt1	:std_logic_vector(4 downto 0);
signal	gn0, gn1	:std_logic_vector(1 downto 0);
signal	indiskb	:std_logic_vector(1 downto 0);
signal	lmount	:std_logic_vector(1 downto 0);
signal	ldpend	:std_logic_vector(1 downto 0);
type cnt_a is array(0 to 1) of integer range 0 to sysclk*400;
signal	ejcnt	:cnt_a;

-- FDC <-> media
signal	f_unit	:std_logic_vector(1 downto 0);
signal	f_cyl	:std_logic_vector(7 downto 0);
signal	f_head, f_mfm	:std_logic;
signal	tbl_req, tbl_inval	:std_logic;
signal	tbl_v	:std_logic;
signal	k_unit	:std_logic;
signal	k_cyl	:std_logic_vector(7 downto 0);
signal	k_head	:std_logic;
signal	nsec	:std_logic_vector(6 downto 0);
signal	trk_off	:std_logic_vector(23 downto 0);
signal	trk_fm	:std_logic;
signal	ent_idx	:std_logic_vector(5 downto 0);
signal	ent		:std_logic_vector(88 downto 0);
type tbl_t is array(0 to 63) of std_logic_vector(88 downto 0);
signal	tbl		:tbl_t;
signal	t_waddr, t_raddr	:std_logic_vector(5 downto 0);
signal	t_wdat	:std_logic_vector(88 downto 0);
signal	t_wr	:std_logic;
signal	timed, cur_d88, cur_2hs, readonly	:std_logic;
signal	ready	:std_logic_vector(1 downto 0);

-- table builder
type bs_t is (bs_idle, bs_mount, bs_toff, bs_hdr, bs_ent, bs_gap, bs_gapdiv0, bs_gapdiv, bs_pos, bs_pos2, bs_xdf, bs_done);
signal	bs		:bs_t;
signal	bcnt	:std_logic_vector(4 downto 0);	-- byte index inside a fetch
signal	bk		:std_logic_vector(6 downto 0);	-- sector index
signal	bn		:std_logic_vector(6 downto 0);	-- sectors in the track (capped to 64)
signal	acc		:std_logic_vector(31 downto 0);	-- assembled little-endian bytes
signal	hdr		:std_logic_vector(23 downto 0);	-- current sector header address
signal	noff	:std_logic_vector(23 downto 0);
signal	e		:std_logic_vector(88 downto 0);
signal	size0	:std_logic_vector(14 downto 0);
signal	sumsz	:std_logic_vector(23 downto 0);
signal	gaptot, gaprem	:std_logic_vector(23 downto 0);
signal	gap3	:std_logic_vector(7 downto 0);
signal	spos	:std_logic_vector(15 downto 0);
signal	mnt_unit	:std_logic;
signal	trackix	:std_logic_vector(8 downto 0);
signal	bmode	:std_logic_vector(1 downto 0);
signal	ntracks	:std_logic_vector(8 downto 0);
signal	gaplen, gapstd, gapmin, ovh, base	:integer range 0 to 16383;
signal	xoff	:std_logic_vector(23 downto 0);
signal	xspt	:std_logic_vector(4 downto 0);
signal	xn		:std_logic_vector(1 downto 0);
type kb_a is array(0 to 1) of std_logic_vector(13 downto 0);
signal	isizek	:kb_a;		-- image size in KB per drive: an XDF/DIM track past it has no IDs

-- rotation
signal	curpos	:std_logic_vector(13 downto 0);
signal	tracklen	:std_logic_vector(13 downto 0);
signal	bdiv	:integer range 0 to sysclk*32/1000;
signal	blen	:integer range 0 to sysclk*32/1000;
signal	btick, itick	:std_logic;
signal	slow, half	:std_logic;	-- d88_real on a D88 unit: every second byte time advances nothing
signal	smode	:std_logic_vector(1 downto 0);

begin
	------------------------------------------------------------------ image byte port
	-- One 512-byte window on the image (diskemu's sbuf scheme): a read or write outside it
	-- writes the window back if dirty and loads the new sector. Sync flushes a dirty window.
	-- A request that needs the SD side is latched (q_*): the port may change owner (FDC to table
	-- builder) before the load completes, and the deferred write must land where it was asked.
	-- A dirty window with the port idle for 0.1 s is synced as well (a write cut short by a controller
	-- reset gets no sync from the FDC), and again every 0.1 s while it stays dirty.
	ack<=mist_ack(0) or mist_ack(1);
	img_busy<='1' when img_rd='1' or img_wr='1' or img_sync='1' or rq_rd='1' or rq_wr='1' or rq_sync='1' or ss/=ss_idle else '0';
	do_rd<=img_rd or rq_rd;
	do_wr<=img_wr or rq_wr;
	do_sync<=img_sync or rq_sync;
	process(clk,dem_rstn)begin
		if(dem_rstn='0')then
			ss<=ss_idle;
			cur_v<='0';
			cur_unit<='0';
			cur_lba<=(others=>'0');
			wrote<='0';
			pend_wr<='0';
			mist_rd<="00";
			mist_wr<="00";
			rq_rd<='0';
			rq_wr<='0';
			rq_sync<='0';
			quiet<=0;
		elsif(clk' event and clk='1')then
			if(img_busy='1' or quiet=sysclk*100)then
				quiet<=0;
			else
				quiet<=quiet+1;
			end if;
			if(ss/=ss_idle)then
				rq_rd<=rq_rd or img_rd;
				rq_wr<=rq_wr or img_wr;
				rq_sync<=rq_sync or img_sync;
			else
				rq_rd<='0';
				rq_wr<='0';
				rq_sync<='0';
			end if;
			case ss is
			when ss_idle =>
				if(do_rd='1' or do_wr='1')then
					q_addr<=img_addr;
					q_wdat<=img_wdat;
					q_unit<=img_unit;
					if(cur_v='1' and img_addr(23 downto 9)=cur_lba and img_unit=cur_unit)then
						if(do_wr='1')then
							wrote<='1';
						end if;
					elsif(wrote='1')then
						mist_wr(conv_integer(cur_unit))<='1';
						pend_wr<=do_wr;
						ss<=ss_wb;
					else
						pend_wr<=do_wr;
						cur_lba<=img_addr(23 downto 9);
						cur_unit<=img_unit;
						mist_rd(conv_integer(img_unit))<='1';
						ss<=ss_rd;
					end if;
				elsif((do_sync='1' or quiet=sysclk*100) and wrote='1')then
					mist_wr(conv_integer(cur_unit))<='1';
					pend_wr<='0';
					q_addr(23 downto 9)<=cur_lba;	-- no load after the write-back
					q_unit<=cur_unit;
					ss<=ss_wb;
				end if;
			when ss_wb =>
				if(ack='1')then
					mist_wr<="00";
					ss<=ss_wb2;
				end if;
			when ss_wb2 =>
				if(ack='0')then
					wrote<='0';
					if(q_addr(23 downto 9)=cur_lba and q_unit=cur_unit)then
						ss<=ss_idle;	-- sync only
					else
						cur_lba<=q_addr(23 downto 9);
						cur_unit<=q_unit;
						mist_rd(conv_integer(q_unit))<='1';
						ss<=ss_rd;
					end if;
				end if;
			when ss_rd =>
				if(ack='1')then
					mist_rd<="00";
					ss<=ss_rd2;
				end if;
			when ss_rd2 =>
				if(ack='0')then
					cur_v<='1';
					if(pend_wr='1')then
						wrote<='1';
					end if;
					ss<=ss_idle;
				end if;
			end case;
			if(lmount/=mist_mounted)then
				-- ponytail: a remount drops the window without writing it back
				cur_v<='0';
				wrote<='0';
			end if;
		end if;
	end process;
	dirty<=wrote;
	busy<=img_busy;	-- with dirty: from the FDC's sector write (img_wr) until the image holds it, no gap
	buf_we<='1' when (ss=ss_idle and do_wr='1' and cur_v='1' and img_addr(23 downto 9)=cur_lba and img_unit=cur_unit) or
					 (ss=ss_rd2 and ack='0' and pend_wr='1') else '0';
	mist_we<=mist_buffwr when ss=ss_rd or ss=ss_rd2 else '0';
	w_addr<=img_addr(8 downto 0) when ss=ss_idle else q_addr(8 downto 0);
	w_wdat<=img_wdat when ss=ss_idle else q_wdat;
	sbuf	:entity work.dpssram generic map(9,8) port map(
		addr1	=>mist_buffaddr,
		wdat1	=>mist_buffdout,
		wr1		=>mist_we,
		rdat1	=>mist_buffdin,
		addr2	=>w_addr,
		wdat2	=>w_wdat,
		wr2		=>buf_we,
		rdat2	=>bufq,
		clk		=>clk
	);
	img_rdat<=bufq;
	f_busy<='1' when img_busy='1' or bs/=bs_idle else '0';
	tbl_rdyx<='1' when tbl_v='1' and bs=bs_idle and tbl_req='0' and k_unit=f_unit(0) and k_cyl=f_cyl and k_head=f_head else '0';
	mist_lba<=x"0000" & '0' & cur_lba;

	-- the FDC owns the port while the table is valid; the builder otherwise
	img_addr<=f_addr when bs=bs_idle else b_addr;
	img_rd	<=f_rd when bs=bs_idle else b_rd;
	img_wr	<=f_wr when bs=bs_idle else '0';
	img_sync<=f_sync when bs=bs_idle else '0';
	img_wdat<=f_wdat;
	img_unit<=f_unit(0) when bs=bs_idle else mnt_unit;

	------------------------------------------------------------------ media per drive
	cur_d88<=d88(conv_integer(f_unit(0)));
	cur_2hs<=is2hs(conv_integer(f_unit(0)));
	readonly<=wprot(conv_integer(f_unit(0)));
	timed<=cur_d88;
	ready<=((fd_motor and indiskb(1)) or opm_ct2) & ((fd_motor and indiskb(0)) or opm_ct2);
	indisk<=indiskb;
	xspt<=spt0 when f_unit(0)='0' else spt1;
	xn<=gn0 when f_unit(0)='0' else gn1;
	bmode<=mode0 when mnt_unit='0' else mode1;
	ntracks<='0' & x"52" when bmode="00" else '0' & x"a4";	-- D88 track table entries: a track past them has no IDs

	------------------------------------------------------------------ rotation
	-- One rotation position for the selected drive, as FDemu: tracklen bytes per turn,
	-- 8 bit cells of 4 us (2D/2DD) or 2 us (2HD) per MFM byte, twice that in FM.
	smode<=mode0 when dsel(0)='0' else mode1;
	tracklen<=	conv_std_logic_vector(10416,14) when smode="10" else
				conv_std_logic_vector(12500,14) when smode="11" else
				conv_std_logic_vector(6250,14);
	blen<=	sysclk*8*4/1000 when smode(1)='0' and trk_fm='1' else
			sysclk*8*2/1000 when smode(1)='0' else
			sysclk*8*2/1000 when trk_fm='1' else
			sysclk*8/1000;
	-- blen is half the real byte time (D88 at twice the drive's speed: loads in half the time); d88_real counts two
	-- of them per byte, the datasheet's 360 rpm (2HD) / 300 rpm, as upstream's FDC_timing bit rates
	slow<=d88_real and d88(conv_integer(dsel(0)));
	process(clk,dem_rstn)begin
		if(dem_rstn='0')then
			curpos<=(others=>'0');
			half<='0';
			bdiv<=0;
			btick<='0';
			itick<='0';
		elsif(clk' event and clk='1')then
			btick<='0';
			itick<='0';
			-- the medium waits while a D88 command waits on an SD transfer: the Pocket's bridge takes milliseconds per
			-- 512-byte window, longer than the gap between sectors, and every miss cost a whole turn (a cylinder took
			-- 1.5 s instead of 0.17 s at 3 ms per read). IDs, order and index counts are as with a zero-latency image.
			if(fd_motor='1' and not (timed='1' and ss/=ss_idle))then
				if(bdiv+1>=blen)then
					bdiv<=0;
					half<=slow and not half;
					if(slow='0' or half='1')then
						btick<='1';
						if(curpos>=tracklen-1)then
							curpos<=(others=>'0');
							itick<='1';
						else
							curpos<=curpos+1;
						end if;
					end if;
				else
					bdiv<=bdiv+1;
				end if;
			end if;
		end if;
	end process;

	------------------------------------------------------------------ sector table
	process(clk)begin
		if(clk' event and clk='1')then
			if(t_wr='1')then
				tbl(conv_integer(t_waddr))<=t_wdat;
			end if;
			ent<=tbl(conv_integer(t_raddr));
		end if;
	end process;
	t_raddr<=ent_idx when bs=bs_idle else bk(5 downto 0);

	-- diskemu's gap3 rule (fs_gapsum/fs_gapdiv), per media mode and density of the first sector
	gaplen<=	6250 when bmode(1)='0' and trk_fm='0' else
				10416 when bmode="10" and trk_fm='0' else
				12500 when trk_fm='0' else
				3125 when bmode(1)='0' else
				5208 when bmode="10" else
				6250;
	gapstd<=	54 when trk_fm='0' and size0<=x"100" else
				84 when trk_fm='0' and size0<=x"200" else
				116 when trk_fm='0' else
				27 when size0<=x"80" else
				42 when size0<=x"100" else
				58;
	gapmin<=10 when trk_fm='0' else 5;
	ovh<=65 when trk_fm='0' else 36;		-- bytes per sector besides data and gap3
	base<=81 when trk_fm='0' else 41;		-- gap0 + first sync start

	process(clk,dem_rstn)
	variable sz	:std_logic_vector(14 downto 0);
	variable ix	:std_logic_vector(12 downto 0);
	variable toff	:std_logic_vector(23 downto 0);
	begin
		if(dem_rstn='0')then
			bs<=bs_idle;
			tbl_v<='0';
			b_rd<='0';
			b_addr<=(others=>'0');
			t_wr<='0';
			indiskb<="00";
			lmount<="00";
			ldpend<="00";
			d88<="00";
			wprot<="00";
			isdim<="00";
			is2hs<="00";
			hd80<="00";
			mode0<="10";
			mode1<="10";
			spt0<="01000";
			spt1<="01000";
			gn0<="11";
			gn1<="11";
			nsec<=(others=>'0');
			trk_fm<='0';
			ejcnt<=(0,0);
			mnt_unit<='0';
		elsif(clk' event and clk='1')then
			b_rd<='0';
			t_wr<='0';
			if(tbl_inval='1')then
				tbl_v<='0';
			end if;
			-- mount / eject (upstream XDF path: disk out for 400 ms around a change)
			lmount<=mist_mounted;
			for u in 0 to 1 loop
				if(mist_mounted(u)='1' and lmount(u)='0')then
					indiskb(u)<='0';
					if((u=0 and k_unit='0') or (u=1 and k_unit='1'))then
						tbl_v<='0';
					end if;
					if(mist_imgsize/=x"00000000")then
						d88(u)<=is_d88;
						isizek(u)<=mist_imgsize(23 downto 10);
						wprot(u)<=mist_readonly(u);
						isdim(u)<='0';
						is2hs(u)<='0';
						hd80(u)<='0';
						if(u=0)then spt0<="01000"; gn0<="11"; mode0<="10"; else spt1<="01000"; gn1<="11"; mode1<="10"; end if;
						if(is_d88='1' or mist_imgsize(8 downto 0)="100000000")then
							isdim(u)<=not is_d88;
							ldpend(u)<='1';		-- header byte(s) to read
						end if;
						ejcnt(u)<=sysclk*400;
					end if;
				elsif(eject(u)='1')then
					indiskb(u)<='0';
				elsif(ejcnt(u)/=0)then
					if(ejcnt(u)=1 and ldpend(u)='0')then
						indiskb(u)<='1';
					end if;
					if(ejcnt(u)/=1 or ldpend(u)='0')then
						ejcnt(u)<=ejcnt(u)-1;
					end if;
				end if;
			end loop;

			case bs is
			when bs_idle =>
				if(ldpend/="00")then
					mnt_unit<=not ldpend(0);
					bcnt<=(others=>'0');
					b_addr<=(others=>'0');
					if(d88(conv_integer(not ldpend(0)))='1')then
						b_addr<=x"00001a";
					end if;
					b_rd<='1';
					bs<=bs_mount;
				elsif(tbl_req='1' and not (tbl_v='1' and k_unit=f_unit(0) and k_cyl=f_cyl and k_head=f_head))then
					tbl_v<='0';
					k_unit<=f_unit(0);
					k_cyl<=f_cyl;
					k_head<=f_head;
					mnt_unit<=f_unit(0);
					trackix<=f_cyl & f_head;
					bk<=(others=>'0');
					bcnt<=(others=>'0');
					if(cur_d88='1')then
						b_addr<=(x"000" & '0' & f_cyl & f_head & "00") + x"20";
						b_rd<='1';
						bs<=bs_toff;
					else
						trk_fm<='0';
						xoff<=(others=>'0');
						bs<=bs_xdf;
					end if;
				end if;
			-- mount: D88 bytes 0x1A (protect) and 0x1B (media); DIM byte 0 (type)
			when bs_mount =>
				if(img_busy='0' and b_rd='0')then
					if(isdim(conv_integer(mnt_unit))='1')then
						-- types as diskemu_misterFDC: 00 2HD, 01 2HS, 02 2HC (or 2HS by size), 03 2HDE, 09 2HQ, 11 = 26x256
						case img_rdat is
						when x"01" =>	sz:="00000000" & "0100111";	-- 9 x 1024, 2HS numbering
							is2hs(conv_integer(mnt_unit))<='1';
						when x"02" =>
							if(mist_imgsize=x"00168100")then
								sz:="00000000" & "0100111"; is2hs(conv_integer(mnt_unit))<='1';
							else
								sz:="00000000" & "0111110";
							end if;
						when x"03" =>	sz:="00000000" & "0100111"; hd80(conv_integer(mnt_unit))<='1';
						when x"09" =>	sz:="00000000" & "1001010";
						when x"11" =>	sz:="00000000" & "1101001";
						when others =>	sz:="00000000" & "0100011";
						end case;
						if(mnt_unit='0')then spt0<=sz(6 downto 2); gn0<=sz(1 downto 0); else spt1<=sz(6 downto 2); gn1<=sz(1 downto 0); end if;
						ldpend(conv_integer(mnt_unit))<='0';
						bs<=bs_idle;
					elsif(bcnt=0)then
						wprot(conv_integer(mnt_unit))<=mist_readonly(conv_integer(mnt_unit)) or img_rdat(4);
						bcnt<=bcnt+1;
						b_addr<=x"00001b";
						b_rd<='1';
					else
						if(mnt_unit='0')then mode0<=img_rdat(5 downto 4); else mode1<=img_rdat(5 downto 4); end if;
						ldpend(conv_integer(mnt_unit))<='0';
						bs<=bs_idle;
					end if;
				end if;
			-- D88: this track's and the next track's offsets
			when bs_toff =>
				if(img_busy='0' and b_rd='0')then
					acc<=img_rdat & acc(31 downto 8);
					bcnt<=bcnt+1;
					if(bcnt=3)then
						hdr<=acc(31 downto 8);
					end if;
					if(bcnt=7)then
						noff<=acc(31 downto 8);
						bcnt<=(others=>'0');
						if(('0' & trackix)>=ntracks or hdr=0)then
							bn<=(others=>'0');
							bs<=bs_done;
						else
							trk_off<=hdr;
							sumsz<=(others=>'0');
							b_addr<=hdr;
							b_rd<='1';
							bs<=bs_hdr;
						end if;
					else
						b_addr<=b_addr+1;
						b_rd<='1';
					end if;
				end if;
			-- D88: walk the sector headers (C,H,R,N, count, density, mark, status, ..., size)
			when bs_hdr =>
				if(img_busy='0' and b_rd='0')then
					case conv_integer(bcnt) is
					when 0 =>	e(31 downto 24)<=img_rdat;
					when 1 =>	e(23 downto 16)<=img_rdat;
					when 2 =>	e(15 downto 8)<=img_rdat;
					when 3 =>	e(7 downto 0)<=img_rdat;
					when 4 =>	if(bk=0 and img_rdat>x"40")then bn<="1000000";
								elsif(bk=0)then bn<=img_rdat(6 downto 0); end if;
					when 5 =>	if(bk=0 and img_rdat/=x"00")then bn<="1000000"; end if;	-- ponytail: 64 headers per track kept
					when 6 =>	if(bk=0)then trk_fm<=img_rdat(6); end if;
								e(74)<=img_rdat(6);
					when 7 =>	e(71)<=img_rdat(4);
					when 8 =>	e(72)<='0'; e(73)<='0';
								if(img_rdat=x"a0")then e(72)<='1'; end if;	-- ID CRC error
								if(img_rdat=x"b0")then e(73)<='1'; end if;	-- data CRC error
					when 14 =>	e(63 downto 56)<=img_rdat;
					when others =>
					end case;
					if(bcnt=15)then
						sz:=img_rdat(6 downto 0) & e(63 downto 56);
						e(70 downto 56)<=sz;
						e(55 downto 32)<=b_addr+1;
						if(bk=0)then
							size0<=sz;
						end if;
						bs<=bs_ent;
					else
						bcnt<=bcnt+1;
						b_addr<=b_addr+1;
						b_rd<='1';
					end if;
				end if;
			when bs_ent =>
				t_waddr<=bk(5 downto 0);
				t_wdat<=e;
				t_wr<='1';
				sumsz<=sumsz+e(70 downto 56);
				hdr<=e(55 downto 32)+e(70 downto 56);
				if(bk+1>=bn)then
					bk<=(others=>'0');
					-- diskemu: total = max(first-size estimate, real span) when the next track follows
					gaptot<=conv_std_logic_vector(base,24)+bn*(ovh+size0);
					bs<=bs_gap;
				else
					bk<=bk+1;
					bcnt<=(others=>'0');
					b_addr<=e(55 downto 32)+e(70 downto 56);
					b_rd<='1';
					bs<=bs_hdr;
				end if;
			when bs_gap =>
				if(bn=0)then
					bs<=bs_done;
				else
					if(('0' & trackix)+1<ntracks and noff>trk_off and noff-trk_off<x"010000" and
						(conv_std_logic_vector(base,24)+bn*conv_std_logic_vector(ovh-16,8)+(noff-trk_off))>gaptot)then
						gaptot<=conv_std_logic_vector(base,24)+bn*conv_std_logic_vector(ovh-16,8)+(noff-trk_off);
					end if;
					bs<=bs_gapdiv0;
				end if;
			when bs_gapdiv0 =>
				spos<=conv_std_logic_vector(base,16);
				if(gaptot>=gaplen)then
					gap3<=conv_std_logic_vector(gapmin,8);
					bs<=bs_pos;
				else
					gaprem<=gaplen-gaptot;
					gap3<=(others=>'0');
					bs<=bs_gapdiv;
				end if;
			when bs_gapdiv =>
				if(gap3<gapstd and gaprem>=bn)then
					gaprem<=gaprem-bn;
					gap3<=gap3+1;
				else
					if(gap3<gapmin)then
						gap3<=conv_std_logic_vector(gapmin,8);
					end if;
					bs<=bs_pos;
				end if;
			-- second pass: position of every sector's sync in the rotation
			when bs_pos =>
				bs<=bs_pos2;
			when bs_pos2 =>
				-- pragma translate_off
				report "tbl " & integer'image(conv_integer(k_cyl)) & "/" & std_logic'image(k_head) & " k=" & integer'image(conv_integer(bk)) &
					" R=" & integer'image(conv_integer(ent(15 downto 8))) & " pos=" & integer'image(conv_integer(spos)) &
					" off=" & integer'image(conv_integer(ent(55 downto 32))) & " size=" & integer'image(conv_integer(ent(70 downto 56))) &
					" crci=" & std_logic'image(ent(72)) & " gap3=" & integer'image(conv_integer(gap3)) & " n=" & integer'image(conv_integer(bn));
				-- pragma translate_on
				t_waddr<=bk(5 downto 0);
				t_wdat<=spos(13 downto 0) & ent(74 downto 0);
				if(spos>=x"4000")then
					t_wdat(88 downto 75)<=(others=>'1');	-- past the track end: never under the head
				end if;
				t_wr<='1';
				spos<=spos+ovh+ent(70 downto 56)+gap3;
				if(bk+1>=bn)then
					bs<=bs_done;
				else
					bk<=bk+1;
					bs<=bs_pos;
				end if;
			-- XDF/DIM/HDM: the table follows from the geometry
			when bs_xdf =>
				bn<="00" & xspt;
				e(31 downto 24)<=k_cyl;
				if(hd80(conv_integer(k_unit))='1')then
					if(k_head='1')then e(23 downto 16)<=x"81";
					elsif(k_cyl=0 and bk=0)then e(23 downto 16)<=x"00";
					else e(23 downto 16)<=x"80"; end if;
				else
					e(23 downto 16)<="0000000" & k_head;
				end if;
				if(is2hs(conv_integer(k_unit))='1' and not (k_cyl=0 and k_head='0' and bk=0))then
					e(15 downto 8)<=('0' & bk)+x"0a";
				else
					e(15 downto 8)<=('0' & bk)+x"01";
				end if;
				e(7 downto 0)<="000000" & xn;
				-- ((cyl*2+head)*spt+k) << (7+N), plus the DIM header
				sz:=conv_std_logic_vector(128,15);
				case xn is
				when "00" => sz:=conv_std_logic_vector(128,15);
				when "01" => sz:=conv_std_logic_vector(256,15);
				when "10" => sz:=conv_std_logic_vector(512,15);
				when others => sz:=conv_std_logic_vector(1024,15);
				end case;
				e(70 downto 56)<=sz;
				e(55 downto 32)<=xoff;
				e(88 downto 72)<=(others=>'0');
				e(71)<='0';
				bs<=bs_ent;
				if(bk=0)then
					ix:=(k_cyl(6 downto 0) & k_head)*xspt;
					case xn is
					when "00" => toff:=("0000" & ix & "0000000") + (x"000" & "000" & isdim(conv_integer(k_unit)) & x"00");
					when "01" => toff:=("000" & ix & "00000000") + (x"000" & "000" & isdim(conv_integer(k_unit)) & x"00");
					when "10" => toff:=("00" & ix & "000000000") + (x"000" & "000" & isdim(conv_integer(k_unit)) & x"00");
					when others => toff:=('0' & ix & "0000000000") + (x"000" & "000" & isdim(conv_integer(k_unit)) & x"00");
					end case;
					e(55 downto 32)<=toff;
					-- whole tracks: a track starting at or past the image end (in KB) is not on the disk
					if(k_cyl(7)='1' or toff(23 downto 10)>=isizek(conv_integer(k_unit)))then
						bn<=(others=>'0');
						bs<=bs_done;
					end if;
				end if;
			when bs_done =>
				nsec<=bn;
				tbl_v<='1';
				bs<=bs_idle;
			when others =>
				bs<=bs_idle;
			end case;
			-- XDF table: next offset follows the previous entry
			if(bs=bs_ent and cur_d88='0' and bk+1<bn)then
				xoff<=e(55 downto 32)+e(70 downto 56);
				b_rd<='0';
				bs<=bs_xdf;
			elsif(bs=bs_ent and cur_d88='0')then
				bk<=(others=>'0');
				bs<=bs_done;
			end if;
			-- a write to a D88 image may change sector marks: rebuild the table on the next command
			if(f_sync='1' and cur_d88='1' and bs=bs_idle)then
				tbl_v<='0';
			end if;
		end if;
	end process;

	------------------------------------------------------------------ the controller
	fdc	:entity work.fdu_fdc generic map(85,2,100) port map(
		RDn		=>RDn,
		WRn		=>WRn,
		CSn		=>CSn,
		A0		=>A0,
		WDAT	=>WDAT,
		RDAT	=>RDAT,
		DATOE	=>DATOE,
		DACKn	=>DACKn,
		DRQ		=>DRQ,
		TC		=>TC,
		INTn	=>INTn,
		WAITIN	=>'0',
		ready	=>ready,
		dsel	=>dsel,
		readonly	=>readonly,
		timed	=>timed,
		is2hs	=>cur_2hs,
		trk_fm	=>trk_fm,
		tracklen	=>tracklen,
		curpos	=>curpos,
		btick	=>btick,
		itick	=>itick,
		unit	=>f_unit,
		cyl		=>f_cyl,
		head	=>f_head,
		mfm		=>f_mfm,
		tbl_req	=>tbl_req,
		tbl_rdy	=>tbl_rdyx,
		tbl_inval	=>tbl_inval,
		trk_off	=>trk_off,
		nsec	=>nsec,
		ent_idx	=>ent_idx,
		ent		=>ent,
		img_addr	=>f_addr,
		img_rd	=>f_rd,
		img_wr	=>f_wr,
		img_sync	=>f_sync,
		img_wdat	=>f_wdat,
		img_rdat	=>img_rdat,
		img_busy	=>f_busy,
		seekwait	=>seekwait,
		txwait	=>txwait,
		ismode	=>'0',
		hmssft	=>hmssft,
		bitsft	=>bitsft,
		sys_ce	=>sys_ce,
		clk		=>clk,
		rstn	=>rstn
	);
	mfm<=f_mfm;
end rtl;
